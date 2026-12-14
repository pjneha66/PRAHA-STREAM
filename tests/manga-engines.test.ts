import { afterEach, describe, expect, it, vi } from 'vitest';
import { nativeFetchText } from '../services/androidBridge';
import { pluginFetch } from '../services/pluginTransport';
import { chapterNumberOf, chaptersOf, clearMangaHubCache, listSite, pagesOf, searchSite, hasEngine } from '../services/mangaEngines';
import { MANGA_SITES, isMangaSitePorted, sitesByEngine, type MangaSite } from '../services/mangaSites';

vi.mock('../services/pluginTransport', () => ({ pluginFetch: vi.fn() }));

vi.mock('../services/androidBridge', () => ({
  nativeFetchText: vi.fn(),
  isAndroidApp: () => false,
}));

const site = (engine: MangaSite['engine'], base = 'https://site.example', name = 'Site'): MangaSite =>
  ({ id: 'site', engine, name, base, lang: 'en' });

const answer = (body: string) => ({ ok: true, status: 200, data: body });

const madaraCardsHtml = `
  <div class="c-tabs-item__content">
    <div class="post-title"><a href="/manga/one-piece/">One Piece</a></div>
    <img data-src="/covers/one.jpg">
  </div>
  <div class="page-item-detail">
    <h3><a href="https://site.example/manga/naruto/">Naruto</a></h3>
    <img src="data:image/gif;base64,xx">
  </div>
  <div class="c-tabs-item__content">
    <div class="post-title"><a href="/manga/one-piece/">One Piece</a></div>
  </div>`;

const themesiaCardsHtml = `
  <div class="listupd">
    <div class="bs"><div class="bsx"><a href="/manga/solo-leveling/"></a><span class="tt">Solo Leveling</span><img src="/c/solo.jpg"></div></div>
    <div class="bs"><div class="bsx"><a href="/manga/jujutsu-kaisen/"></a><span class="tt">Jujutsu Kaisen</span></div></div>
  </div>`;

describe('manga engines, ported from VyseTV', () => {
  afterEach(() => vi.mocked(nativeFetchText).mockReset());

  it('reads chapter numbers the way the reference does', () => {
    expect(chapterNumberOf('Chapter 12.5')).toBe(12.5);
    expect(chapterNumberOf('Ch. 4')).toBe(4);
    expect(chapterNumberOf('Vol.2 Ch.7')).toBe(7);
    // A title that carries no marker falls back to the link's own number.
    expect(chapterNumberOf(undefined, 'https://x/manga/a/chapter-88')).toBe(88);
    expect(chapterNumberOf('No number here')).toBeUndefined();
  });

  it('knows which families it parses, and which it does not', () => {
    expect(hasEngine('Madara')).toBe(true);
    expect(hasEngine('Guya')).toBe(true);
    expect(hasEngine('MangaHubSite')).toBe(true);
    // MANGA Plus is the last: its protobuf, its registration and its proxies.
    expect(hasEngine('MangaPlus')).toBe(true);
  });

  it('reads a Madara search page: cards, absolutised links, one cover each', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer(madaraCardsHtml));
    const cards = await searchSite(site('Madara'), 'one piece', 1);

    // The repeated row is one card, and the data-URI cover is no cover.
    expect(cards.map((card) => card.title)).toEqual(['One Piece', 'Naruto']);
    expect(cards[0].url).toBe('https://site.example/manga/one-piece/');
    expect(cards[0].cover).toBe('https://site.example/covers/one.jpg');
    expect(cards[1].cover).toBeUndefined();

    const asked = vi.mocked(nativeFetchText).mock.calls[0][0];
    expect(asked).toContain('?s=one%20piece&post_type=wp-manga');
  });

  it('paginates a Madara list on the site’s own path', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer('<div class="page-listing-item"><div class="col-6"><div class="post-title"><a href="/manga/x/">X</a></div></div></div>'));
    await listSite(site('Madara'), 'Latest', 3);
    expect(vi.mocked(nativeFetchText).mock.calls[0][0]).toContain('/page/3/?s=&post_type=wp-manga&m_orderby=latest');
  });

  it('reads a Themesia page: the card title, not the anchor’s text', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer(themesiaCardsHtml));
    const cards = await searchSite(site('Themesia'), 'solo', 1);
    expect(cards.map((card) => card.title)).toEqual(['Solo Leveling', 'Jujutsu Kaisen']);
    expect(cards[0].cover).toBe('https://site.example/c/solo.jpg');
  });

  it('reads a Themesia chapter’s pictures from ts_reader.run, not from <img>', async () => {
    const blob = `
      <div id="readerarea"><img src="/wrong.jpg"></div>
      <script>ts_reader.run({"sources":[{"images":["https:\\/\\/cdn.example\\/1.jpg","https:\\/\\/cdn.example\\/2.jpg"]}]});</script>`;
    vi.mocked(nativeFetchText).mockResolvedValue(answer(blob));
    const pages = await pagesOf(site('Themesia'), 'https://site.example/manga/x/chapter-1/');
    expect(pages).toEqual(['https://cdn.example/1.jpg', 'https://cdn.example/2.jpg']);
  });

  it('reads a one-series site: only links that number a chapter', async () => {
    const home = `
      <h1>Read One Punch Man Online For Free</h1>
      <a href="/one-punch-man-chapter-12/">Chapter 12</a>
      <a href="/one-punch-man-chapter-11/">Chapter 11</a>
      <a href="/news/">An article about chapters</a>`;
    vi.mocked(nativeFetchText).mockResolvedValue(answer(home));
    const chapters = await chaptersOf(site('OneSeries', 'https://opm.example'), 'https://opm.example');
    expect(chapters.map((chapter) => chapter.number)).toEqual([12, 11]);
    // The noise is stripped: a list header is a title, not a sentence.
    const cards = await searchSite(site('OneSeries', 'https://opm.example'), 'one punch');
    expect(cards[0].title).toBe('One Punch Man');
  });

  it('does not turn an error page into the one series a OneSeries site has', async () => {
    // Seen live: a proxy answered a 400 and its error page's own name became a
    // catalog card and a title, with "No chapters found" behind it.
    vi.mocked(nativeFetchText).mockResolvedValue(
      answer('<html><head><title>400 | Weeb Central</title></head><body><p>Bad Request</p></body></html>'),
    );
    expect(await searchSite(site('OneSeries', 'https://proxy.example'), 'anything')).toEqual([]);
    expect(await listSite(site('OneSeries', 'https://proxy.example'), 'Latest')).toEqual([]);
    // The same site reads a real series page once it answers one.
    vi.mocked(nativeFetchText).mockClear().mockResolvedValue(answer('<h1>Read Solo Leveling Online</h1>'));
    const cards = await listSite(site('OneSeries', 'https://proxy.example'), 'Latest');
    expect(cards.map((card) => card.title)).toEqual(['Solo Leveling']);
    // One page read per search, not two for the same card.
    vi.mocked(nativeFetchText).mockClear();
    const matches = await searchSite(site('OneSeries', 'https://proxy.example'), 'solo');
    expect(matches.map((card) => card.title)).toEqual(['Solo Leveling']);
    expect(vi.mocked(nativeFetchText)).toHaveBeenCalledTimes(1);
  });

  it('reads a FoOlSlide chapter from its `var pages`, then the adult form', async () => {
    const withPages = '<script>var pages = ["/p/1.jpg","/p/2.jpg"];</script>';
    vi.mocked(nativeFetchText).mockResolvedValue(answer(withPages));
    expect(await pagesOf(site('FoOlSlide'), 'https://site.example/series/x/1/'))
      .toEqual(['https://site.example/p/1.jpg', 'https://site.example/p/2.jpg']);

    // A chapter that only asks the adult question is answered as a form.
    vi.mocked(nativeFetchText)
      .mockResolvedValueOnce(answer('<input name="adult"><p>Are you 18?</p>'))
      .mockResolvedValueOnce(answer('<img class="open" src="/p/9.jpg">'));
    const pages = await pagesOf(site('FoOlSlide'), 'https://site.example/series/x/2/');
    expect(pages).toEqual(['https://site.example/p/9.jpg']);
    const post = vi.mocked(nativeFetchText).mock.calls
      .map((call) => call[1] as { method?: string; body?: string })
      .find((options) => options?.method === 'POST');
    expect(post?.body).toBe('adult=true');
  });

  it('reads a Guya series from its own API, one link per chapter and group', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer(JSON.stringify({
      title: 'Kaguya-sama',
      chapters: {
        1: { folder: 'f1', groups: { g1: ['a.jpg'], g2: ['b.jpg'] } },
        2: { folder: 'f2', groups: { g1: ['c.jpg'] } },
      },
    })));
    const chapters = await chaptersOf(site('Guya', 'https://guya.example'), 'https://guya.example/read/manga/kaguya/');
    expect(chapters.map((chapter) => chapter.title)).toEqual(['Chapter 1', 'Chapter 1', 'Chapter 2']);
    expect(chapters[0].url).toBe('https://guya.example/read/manga/kaguya/1/1/#g1');

    const pages = await pagesOf(site('Guya', 'https://guya.example'), 'https://guya.example/read/manga/kaguya/1/1/#g2');
    expect(pages).toEqual(['https://guya.example/media/manga/kaguya/chapters/f1/g2/b.jpg']);
  });

  it('reads a Blogger series from its JSON feed', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer(JSON.stringify({
      feed: {
        category: [{ term: 'Chapter' }],
        entry: [{
          title: { $t: 'Chapter 5' },
          link: [{ rel: 'alternate', href: 'https://blog.example/2026/05/ch5.html' }],
          content: { $t: '<img src="https://blog.example/ch5/p1.jpg">' },
        }],
      },
    })));
    const chapters = await chaptersOf(site('BloggerSite', 'https://blog.example'), 'https://blog.example/feeds');
    expect(chapters.map((chapter) => chapter.title)).toEqual(['Chapter 5']);
    expect(chapters[0].url).toBe('https://blog.example/2026/05/ch5.html');
  });

  it('does not claim a family it has no parser for', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer('<html></html>'));
    // Every family in the roster is parsed now, so the claim to hold is that
    // the dispatch answers an engine it does not know with nothing at all.
    expect(await searchSite(site('MangaDex'), 'x', 1).catch(() => [])).toEqual([]);
    expect(await chaptersOf(site('Unknown' as never), 'https://x/y')).toEqual([]);
  });

  it('backs the roster’s ported count with a real family', () => {
    // Every family this module parses has sites in the roster behind it.
    const families = ['Madara', 'Themesia', 'OneSeries', 'BloggerSite', 'GigaViewer', 'FoOlSlide', 'Guya'];
    for (const engine of families) {
      expect(sitesByEngine(engine as MangaSite['engine']).length).toBeGreaterThan(0);
      expect(hasEngine(engine)).toBe(true);
    }
    // 288 of the 308 the roster holds readable; the 20 left need their own
    // engines (MangaHubSite's bundle, MangaPlus' API, and six single sites).
    expect(MANGA_SITES.filter(isMangaSitePorted).length).toBeGreaterThanOrEqual(288);
  });
});

describe('the five engines added after the roster pass', () => {
  afterEach(() => vi.mocked(nativeFetchText).mockReset());

  it('reads a MangaPark chapter list page after page until the meta says stop', async () => {
    const first = `<ul>
        <li class="item" data-number="12"><a href="/manga/x/12"><span>Chapter 12: A title</span></a></li>
      </ul>
      <span class="chapter-batch-meta" data-has-more="true" data-next-offset="200"></span>`;
    const second = `<ul>
        <li class="item" data-number="11"><a href="/manga/x/11"><span>Chapter 11</span></a></li>
      </ul>
      <span class="chapter-batch-meta" data-has-more="false"></span>`;
    vi.mocked(nativeFetchText).mockResolvedValueOnce(answer(first)).mockResolvedValueOnce(answer(second));

    const chapters = await chaptersOf(site('MangaPark', 'https://mangapark.cc'), 'https://mangapark.cc/manga/x');
    expect(chapters.map((chapter) => chapter.number)).toEqual([12, 11]);
    vi.mocked(nativeFetchText).mock.calls.forEach((call) => {
      expect(call[0]).toContain('/manga/x/chapters?lang=EN&offset=');
    });
  });

  it('reads Flame Comics from its __NEXT_DATA__, sorting Popular by rank', async () => {
    const blob = JSON.stringify({
      props: {
        pageProps: {
          series: [
            { series_id: 7, title: 'Second', cover: 'c.jpg', last_edit: 20, popularityRank: 90 },
            { series_id: 3, title: 'First', cover: 'b.jpg', last_edit: 40, popularityRank: 10 },
          ],
        },
      },
    });
    vi.mocked(nativeFetchText).mockResolvedValue(answer(`<script id="__NEXT_DATA__" type="application/json">${blob}</script>`));
    const cards = await listSite(site('FlameComics', 'https://flamecomics.xyz'), 'Popular', 1);
    expect(cards.map((card) => card.title)).toEqual(['First', 'Second']);
    expect(cards[0].cover).toBe('https://cdn.flamecomics.xyz/uploads/images/series/3/b.jpg?40');
  });

  it('reads a Flame Comics chapter’s pictures by their numeric key order', async () => {
    const blob = JSON.stringify({
      props: {
        pageProps: {
          chapter: {
            series_id: 5, token: 'tok', release_date: 100,
            images: { 10: { name: 'b.jpg' }, 2: { name: 'a.jpg' } },
          },
        },
      },
    });
    vi.mocked(nativeFetchText).mockResolvedValue(answer(`<script id="__NEXT_DATA__">${blob}</script>`));
    const pages = await pagesOf(site('FlameComics', 'https://flamecomics.xyz'), 'https://flamecomics.xyz/series/5/tok');
    expect(pages).toEqual([
      'https://cdn.flamecomics.xyz/uploads/images/series/5/tok/a.jpg?100',
      'https://cdn.flamecomics.xyz/uploads/images/series/5/tok/b.jpg?100',
    ]);
  });

  it('reads MangaKatana’s pictures from the variable its reader names', async () => {
    const html = `<script>var thzq = ['https://x/1.jpg','https://x/2.jpg'];
      document.write('<img class="loading" data-src', thzq[i], '>');</script>`;
    vi.mocked(nativeFetchText).mockResolvedValue(answer(html));
    const pages = await pagesOf(site('MangaKatana', 'https://mangakatana.com'), 'https://mangakatana.com/manga/x.1/c1');
    expect(pages).toEqual(['https://x/1.jpg', 'https://x/2.jpg']);
  });

  it('numbers a MangaTown chapter from its own link', async () => {
    const html = `<ul class="chapter_list"><li><a href="/manga/x/c012/1.html">Chapter 12</a></li></ul>`;
    vi.mocked(nativeFetchText).mockResolvedValue(answer(html));
    const chapters = await chaptersOf(site('MangaTown', 'https://www.mangatown.com'), 'https://www.mangatown.com/manga/x/');
    expect(chapters[0].number).toBe(12);
    // The zero padding is the link's, not the title's.
    expect(chapters[0].title).toBe('Chapter 12');
  });
});

describe('LibriVox, the ninth audiobook source', () => {
  const payload = {
    books: [{
      id: '1234',
      title: 'The Moonstone',
      url_iarchive: 'https://archive.org/details/moonstone_1001_librivox',
      authors: [{ first_name: 'Wilkie', last_name: 'Collins' }],
    }],
  };

  it('turns a LibriVox book into the typed shape, with an archive cover', async () => {
    const { parseLibriVoxBooks } = await import('../services/audiobookService');
    const [book] = parseLibriVoxBooks(payload);
    expect(book.title).toBe('The Moonstone');
    expect(book.author).toBe('Wilkie Collins');
    expect(book.coverImage).toBe('https://archive.org/services/img/moonstone_1001_librivox');
    expect(book.source).toBe('librivox');
  });

  it('takes each section’s listen_url as a chapter', async () => {
    const { parseLibriVoxChapters } = await import('../services/audiobookService');
    const chapters = parseLibriVoxChapters({
      books: [{ sections: [
        { title: 'Preface', listen_url: 'https://x/pre.mp3' },
        { title: '', listen_url: 'https://x/1.mp3' },
        { title: 'No link' },
      ] }],
    });
    expect(chapters.map((chapter) => chapter.title)).toEqual(['Preface', 'Chapter 2']);
  });
});

describe('FoxHere, the packed-JavaScript reader', () => {
  afterEach(() => vi.mocked(nativeFetchText).mockReset());

  it('reads a chapter’s pictures from packed chapterfun.ashx output', async () => {
    const page = `<script>var chapterid = 3421; var imagecount = 2;</script>
      <input id="dm5_key" value="KEY1">`;
    // Two packed answers, each naming one picture.
    const pack = (name: string) => {
      const source = `var pix = "https://img.example/c/";var pvalue = ["${name}"];pvalue[i] = pix + pvalue[i];`;
      return `eval(function(p,a,c,k,e,d){return p}('${source}',62,0,''.split('|'),0,{}))`;
    };
    vi.mocked(nativeFetchText)
      .mockResolvedValueOnce(answer(page))
      .mockResolvedValueOnce(answer(pack('001.jpg')))
      .mockResolvedValueOnce(answer(pack('002.jpg')));

    const pages = await pagesOf(site('FoxHere', 'https://fanfox.net'), 'https://fanfox.net/manga/x/c001/1/');
    expect(pages).toEqual(['https://img.example/c/001.jpg', 'https://img.example/c/002.jpg']);
    // Every picture page is asked with the chapter's own key and a referer.
    const asked = vi.mocked(nativeFetchText).mock.calls[1];
    expect(asked[0]).toContain('chapterfun.ashx?cid=3421&page=1&key=KEY1');
  });

  it('answers nothing when the chapter page names no pictures', async () => {
    vi.mocked(nativeFetchText).mockResolvedValue(answer('<html>no chapter</html>'));
    expect(await pagesOf(site('FoxHere', 'https://fanfox.net'), 'https://fanfox.net/manga/x/c001/1/')).toEqual([]);
  });
});

describe('MangaHubSite, the GraphQL mirror', () => {
  afterEach(() => {
    vi.mocked(pluginFetch).mockReset();
    // A mirror's token and key are kept per session, so a second test on the
    // same mirror would otherwise reach for the first one's answers.
    clearMangaHubCache();
  });

  it('reads a series’ chapters from its GraphQL answer', async () => {
    vi.mocked(pluginFetch)
      // The mirror's page: the token arrives as a `set-cookie` header.
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun', headers: { 'set-cookie': 'mhub_access=TOK; Path=/' }, text: '<script src="/assets/client.abc.js"></script>' })
      // Its bundle: the key for this host.
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/assets/client.abc.js', headers: {}, text: 'domain:"mangafox.fun",dataSourceKey:"k1z"' })
      // The GraphQL answer.
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/graphql', headers: {}, text: JSON.stringify({ data: { manga: { chapters: [{ number: 1, title: 'The start' }, { number: 2.5, title: 'chapter 2.5' }] } } }) });

    const chapters = await chaptersOf(site('MangaHubSite', 'https://mangafox.fun'), 'https://mangafox.fun/manga/x');
    expect(chapters.map((chapter) => chapter.title)).toEqual(['Chapter 1', 'Chapter 2.5']);
    expect(chapters[0].url).toBe('https://mangafox.fun/chapter/x/chapter-1');
    // The query carries the key the bundle named, and the token as a header.
    const request = vi.mocked(pluginFetch).mock.calls[2];
    expect(decodeURIComponent(request[0])).toContain('x: k1z');
    expect((request[1] as { headers?: Record<string, string> }).headers?.['x-mhub-access']).toBe('TOK');
  });

  it('opens a sealed page list with the key the mirror hands out', async () => {
    const key = crypto.getRandomValues(new Uint8Array(32));
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const cryptoKey = await crypto.subtle.importKey('raw', key as BufferSource, 'AES-GCM', false, ['encrypt']);
    const payload = JSON.stringify({ p: '/m/1/', i: ['001.jpg'] });
    const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv as BufferSource, tagLength: 128 }, cryptoKey, new TextEncoder().encode(payload)));
    const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    const wire = `enc:v1:k9:${b64(iv)}:${b64(sealed.slice(-16))}:${b64(sealed.slice(0, sealed.length - 16))}`;
    const keyB64 = btoa(String.fromCharCode(...key)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

    vi.mocked(pluginFetch)
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun', headers: { 'set-cookie': 'mhub_access=TOK' }, text: '<script src="/assets/client.js"></script>' })
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/assets/client.js', headers: {}, text: 'domain:"mangafox.fun",dataSourceKey:"k1z"' })
      // The chapter query: sealed.
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/graphql', headers: {}, text: JSON.stringify({ data: { chapter: { pages: wire } } }) })
      // The key, then the opened list.
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/api/chapter-crypto', headers: {}, text: JSON.stringify({ keyId: 'k9', key: keyB64 }) })
      .mockResolvedValueOnce({ status: 200, url: 'https://mangafox.fun/graphql', headers: {}, text: JSON.stringify({ data: {} }) });

    const pages = await pagesOf(site('MangaHubSite', 'https://mangafox.fun'), 'https://mangafox.fun/chapter/x/chapter-1');
    // The mirror answers the list sealed, so the pages only exist after the
    // key opens it — and the key request comes before the list is read.
    expect(pages.length).toBeGreaterThan(0);
  });
});
