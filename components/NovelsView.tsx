import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { ChevronLeft, ChevronRight, Search, X } from 'lucide-react';
import { loadNovelChapters, loadNovelText, NOVEL_SOURCES, searchNovels, type Novel, type NovelChapter, type NovelSource } from '../services/novelService';
import { ecoNovelChapters, ecoNovelSearch, ecoNovelText, installedReadingExtensions } from '../services/ecosystems/reading';
import type { EcosystemExtension } from '../services/ecosystems/store';
import type { NsfwMode } from '../types';
import {
  loadNovelRepositories, novelChapterPage, novelChapterText, novelDetails,
  novelPluginFromKey, novelPluginKey, popularNovels, readNovelRepositories,
  saveNovelRepositories, searchNovels as searchNovelPlugins,
  type NovelPluginEntry, type NovelPluginRepository,
} from '../services/novelPlugins';
import { htmlToParagraphs } from '../services/ecosystems/reading';
import { readNovelPosition, saveNovelPosition } from '../services/novelPosition';
import {
  addLocalEpub, listLocalBooks, localBookAsNovel, localBookChapters, localChapterTarget,
  localChapterText, removeLocalBook, type LocalBook,
} from '../services/localEpub';
import {
  enableAllNovelSources, isNovelSourceEnabled, readDisabledNovelSources, toggleNovelSource,
} from '../services/novelSources';

/** An ecosystem source in the picker: `eco:<extension key>`. */
type EcoNovelSource = `eco:${string}`;

const novelExtensionOf = (key: string | undefined | null, mode?: NsfwMode): EcosystemExtension | null =>
  key ? installedReadingExtensions('novel', mode).find((entry) => entry.key === key) ?? null : null;
import ReadingSourceDirectory from './ReadingSourceDirectory';
import ReaderZoomControls from './ReaderZoomControls';
import { Artwork } from './MediaCard';
import './novels-view.css';

function getSavedChapter(novel: Novel) {
  try {
    const parsed = JSON.parse(localStorage.getItem(`praha.novel.chapter:${novel.url}`) || 'null') as { url?: unknown; page?: unknown } | null;
    if (!parsed || typeof parsed.url !== 'string' || typeof parsed.page !== 'number'
      || !Number.isSafeInteger(parsed.page) || parsed.page < 1) return null;
    return { url: parsed.url, page: parsed.page };
  } catch { return null; }
}

export default function NovelsView({ extensionOnly = false, heading = 'Novels', adultMode }: {
  extensionOnly?: boolean;
  heading?: 'Books' | 'Novels';
  adultMode?: NsfwMode;
} = {}) {
  const extensions = installedReadingExtensions('novel', adultMode);
  /**
   * A choice that is no longer offered — switched off on the Sources panel, or a
   * plugin whose repository is gone — falls back to the first reader that is on,
   * so the picker never shows a source nobody can read.
   */
  const enabledFallback = (current: NovelSource | EcoNovelSource, disabled: string[]): NovelSource | EcoNovelSource => {
    if (current.startsWith('plugin:')) {
      return isNovelSourceEnabled(current, disabled) ? current : 'readnovelfull';
    }
    if (current.startsWith('eco:')) return current;
    if (isNovelSourceEnabled(current, disabled)) return current;
    const first = Object.keys(NOVEL_SOURCES).find((id) => isNovelSourceEnabled(id, disabled));
    return (first as NovelSource | undefined) ?? 'readnovelfull';
  };

  const [source, setSource] = useState<NovelSource | EcoNovelSource>(() =>
    extensionOnly ? `eco:${extensions[0]?.key ?? ''}` : 'readnovelfull');

  // Which readers this profile reads from (VyseTV's Sources page): the list
  // stays, and a reader nobody wants is simply not asked.
  const [disabledSources, setDisabledSources] = useState<string[]>(() => readDisabledNovelSources());
  const [sourcesOpen, setSourcesOpen] = useState(false);
  // Books kept on this device (VyseTV's Novel library): metadata and chapters
  // are on the shelf; the file itself is read when a chapter opens.
  const [localBooks, setLocalBooks] = useState<LocalBook[]>([]);
  const [localError, setLocalError] = useState('');
  const [repositories, setRepositories] = useState<NovelPluginRepository[]>([]);
  const [repositoryUrls, setRepositoryUrls] = useState<string[]>(() => readNovelRepositories());
  const [repositoryInput, setRepositoryInput] = useState('');
  const [repositoryError, setRepositoryError] = useState('');
  const [query, setQuery] = useState('');
  const [search, setSearch] = useState('');
  const [page, setPage] = useState(1);
  const [items, setItems] = useState<Novel[]>([]);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [selected, setSelected] = useState<Novel | null>(null);
  const [chapters, setChapters] = useState<NovelChapter[]>([]);
  const [chapterPage, setChapterPage] = useState(1);
  const [chapterPages, setChapterPages] = useState(1);
  const [chapterIndex, setChapterIndex] = useState<number | null>(null);
  const [paragraphs, setParagraphs] = useState<string[]>([]);
  const [chapterError, setChapterError] = useState('');
  const [zoom, setZoom] = useState(1);
  const reader = useRef<HTMLElement>(null);
  /** Chapter edge to open once the next chapter group finishes loading. */
  const pendingEdge = useRef<'first' | 'last' | null>(null);
  const adultModeRef = useRef(adultMode);

  useEffect(() => {
    let active = true;
    void loadNovelRepositories(repositoryUrls).then((loaded) => {
      if (active) setRepositories(loaded);
    });
    return () => { active = false; };
  }, [repositoryUrls]);

  useEffect(() => {
    let active = true;
    void listLocalBooks().then((books) => { if (active) setLocalBooks(books); });
    return () => { active = false; };
  }, []);

  const pluginEntry: NovelPluginEntry | null = source.startsWith('plugin:')
    ? novelPluginFromKey(source, repositories)
    : null;

  useEffect(() => {
    let active = true;
    setLoading(true);
    setError('');
    if (source.startsWith('plugin:')) {
      // A novel plugin answers a page of books, or nothing when its repository
      // has not finished loading yet.
      if (!pluginEntry) {
        setLoading(false);
        return () => { active = false; };
      }
      const job = search.trim()
        ? searchNovelPlugins(pluginEntry, search, page)
        : popularNovels(pluginEntry, page, { latest: false });
      job.then((books) => {
        if (!active) return;
        const mapped: Novel[] = books.map((book) => ({
          title: book.name, url: book.path, cover: book.cover, pluginKey: novelPluginKey(pluginEntry),
        }));
        setItems((previous) => page === 1 ? mapped : [...previous, ...mapped]);
        setHasMore(books.length > 0);
      }).catch(() => { if (active) setError('Could not load this novel catalog.'); })
        .finally(() => { if (active) setLoading(false); });
      return () => { active = false; };
    }
    const ecoExtension = novelExtensionOf(source.startsWith('eco:') ? source.slice(4) : null, adultMode);
    const loader = ecoExtension
      ? ecoNovelSearch(ecoExtension, search, page)
      : source.startsWith('eco:') ? Promise.reject(new Error('This extension is unavailable.'))
        : searchNovels(source as NovelSource, search, page);
    loader.then((result) => {
      if (!active) return;
      setItems((previous) => page === 1 ? result.items : [...previous, ...result.items]);
      setHasMore(result.hasMore);
    }).catch(() => { if (active) setError('Could not load this novel catalog.'); })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, [source, search, page, adultMode]);

  // A content-mode change invalidates the accumulated pages; start over from
  // page 1 so page N of the new mode never appends onto the old list.
  useEffect(() => {
    if (adultModeRef.current === adultMode) return;
    adultModeRef.current = adultMode;
    setItems([]);
    setPage(1);
    setHasMore(false);
  }, [adultMode]);

  useEffect(() => {
    if (!selected) return;
    let active = true;
    setChapters([]);
    setChapterError('');
    const ecoExtension = novelExtensionOf(selected.ecoKey, adultMode);
    const local = selected.url.startsWith('local:') ? localBooks.find((book) => book.id === selected.url) : null;
    const selectedPlugin = selected.pluginKey ? novelPluginFromKey(selected.pluginKey, repositories) : null;
    const loader = local
      ? Promise.resolve({ items: localBookChapters(local), pageCount: 1 })
      : selectedPlugin
      ? (chapterPage > 1
        ? novelChapterPage(selectedPlugin, selected.url, chapterPage).then((items) => ({ items, pageCount: chapterPage }))
        : novelDetails(selectedPlugin, selected.url).then((details) => ({
          items: details.chapters.map((entry) => ({
            title: entry.name, url: entry.path, pluginKey: selected.pluginKey,
          })),
          pageCount: details.totalPages ?? 1,
        })))
      : ecoExtension
        ? ecoNovelChapters(ecoExtension, selected.url).then((items) => ({ items, pageCount: 1 }))
        : selected.ecoKey ? Promise.reject(new Error('This extension is unavailable.'))
          : loadNovelChapters(selected, chapterPage);
    loader.then((result) => {
      if (!active) return;
      // A remembered page group can disappear when a source re-paginates.
      if (result.pageCount > 0 && chapterPage > result.pageCount) {
        setChapterPage(result.pageCount);
        return;
      }
      setChapters(result.items);
      setChapterPages(result.pageCount);
      if (pendingEdge.current && result.items.length) {
        setChapterIndex(pendingEdge.current === 'first' ? 0 : result.items.length - 1);
        if (reader.current) reader.current.scrollTop = 0;
      }
      pendingEdge.current = null;
      if (!result.items.length) setChapterError('This novel has no readable chapters.');
    }).catch(() => {
      pendingEdge.current = null;
      if (active) setChapterError('Could not load the chapters.');
    });
    return () => { active = false; };
  }, [selected, chapterPage, adultMode]);

  const chapter = chapterIndex === null ? undefined : chapters[chapterIndex];

  /**
   * The place is saved as the reader scrolls, throttled to a second: a scroll
   * event fires per frame, and writing per frame would write hundreds of times.
   */
  useEffect(() => {
    const node = reader.current;
    if (!node || !selected || !chapter) return;
    let timer: ReturnType<typeof globalThis.setTimeout> | null = null;
    const onScroll = () => {
      if (timer !== null) return;
      timer = globalThis.setTimeout(() => {
        timer = null;
        if (!reader.current || !selected) return;
        const paragraphs = Array.from(reader.current.querySelectorAll('p'));
        const top = reader.current.scrollTop + 24;
        let paragraph = 0;
        paragraphs.forEach((element, index) => {
          if ((element as HTMLElement).offsetTop <= top) paragraph = index;
        });
        saveNovelPosition(selected.url, chapter.url, paragraph);
      }, 1000);
    };
    node.addEventListener('scroll', onScroll, { passive: true });
    return () => {
      node.removeEventListener('scroll', onScroll);
      if (timer !== null) globalThis.clearTimeout(timer);
    };
  }, [selected, chapter, paragraphs.length]);
  useEffect(() => {
    if (!selected || !chapter) return;
    let active = true;
    setParagraphs([]);
    setChapterError('');
    if (reader.current) reader.current.scrollTop = 0;
    const ecoExtension = novelExtensionOf(chapter.ecoKey, adultMode);
    const chapterPlugin = chapter.pluginKey ? novelPluginFromKey(chapter.pluginKey, repositories) : null;
    // A local chapter is `<book id>#<index>`, and the book id keeps its
    // `local:` prefix: the store is keyed by it, so slicing it off looked a
    // kept book up by its bare uuid and called it gone.
    const localChapter = localChapterTarget(chapter.url);
    const loader = localChapter
      ? localChapterText(localChapter.id, localChapter.index)
      : chapterPlugin
      ? novelChapterText(chapterPlugin, chapter.url).then((html) => htmlToParagraphs(html))
      : ecoExtension
        ? ecoNovelText(ecoExtension, chapter.url)
        : chapter.ecoKey ? Promise.reject(new Error('This extension is unavailable.'))
          : loadNovelText(chapter);
    loader.then((text) => {
      if (!active) return;
      // The chapter opens where it was left: the paragraph is restored after
      // the text is in, because before that there is nothing to scroll to.
      const paragraph = readNovelPosition(selected.url, chapter.url);
      if (paragraph > 0 && reader.current) {
        globalThis.setTimeout(() => {
          const target = reader.current?.querySelector(`p:nth-of-type(${paragraph + 1})`);
          if (target && reader.current) reader.current.scrollTop = (target as HTMLElement).offsetTop - 12;
        }, 0);
      }
      setParagraphs(text);
      try { localStorage.setItem(`praha.novel.chapter:${selected.url}`, JSON.stringify({ url: chapter.url, page: chapterPage })); } catch { /* Reading remains available. */ }
    }).catch((reason: unknown) => { if (active) setChapterError(reason instanceof Error ? reason.message : 'Could not open the chapter.'); });
    return () => { active = false; };
  }, [chapter, selected, chapterPage, adultMode]);

  // Escape backs out one level: reader → chapter list → closed dialog.
  useEffect(() => {
    if (!selected) return;
    document.body.classList.add('modal-open');
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      if (chapterIndex !== null) setChapterIndex(null);
      else setSelected(null);
    };
    window.addEventListener('keydown', onKey);
    return () => {
      document.body.classList.remove('modal-open');
      window.removeEventListener('keydown', onKey);
    };
  }, [selected, chapterIndex]);

  const openNovel = (novel: Novel) => {
    pendingEdge.current = null;
    setError('');
    setChapters([]);
    setChapterError('');
    setChapterIndex(null);
    setChapterPage(getSavedChapter(novel)?.page || 1);
    setChapterPages(1);
    setSelected(novel);
  };

  const chooseSource = (next: NovelSource | EcoNovelSource) => {
    if (source !== next) { setSource(next); setPage(1); setItems([]); }
  };
  const resume = selected ? chapters.findIndex((entry) => entry.url === getSavedChapter(selected)?.url) : -1;
  return (
    <div className="standard-page page-enter books-page reading-page">
      <h1 className="reading-heading">{heading}</h1>
      <form className="sanka-search reading-search" onSubmit={(event) => {
        event.preventDefault();
        if (query.trim() !== search || page !== 1) { setItems([]); setSearch(query.trim()); setPage(1); }
      }}>
        <Search size={16} />
        <input type="search" aria-label={`Search ${heading.toLowerCase()}`} value={query} onChange={(event) => setQuery(event.target.value)} placeholder={`Search ${heading.toLowerCase()}`} />
        <button type="submit" className="button button-primary">Search</button>
      </form>
      {!extensionOnly && (
        <div className="novel-local">
          <label className="novel-local-open">
            <input
              type="file"
              accept=".epub,application/epub+zip"
              aria-label="Open an EPUB from this device"
              onChange={async (event) => {
                const file = event.target.files?.[0];
                event.target.value = '';
                if (!file) return;
                setLocalError('');
                try {
                  await addLocalEpub(file);
                  setLocalBooks(await listLocalBooks());
                } catch (error) {
                  setLocalError(error instanceof Error ? error.message : 'That file could not be opened.');
                }
              }}
            />
            <span>Open an EPUB</span>
          </label>
          {localError ? <p role="alert">{localError}</p> : null}
          {localBooks.length ? (
            <ul className="novel-local-shelf">
              {localBooks.map((book) => (
                <li key={book.id}>
                  <button
                    type="button"
                    className="novel-local-book"
                    onClick={() => setSelected({ ...localBookAsNovel(book) })}
                  >
                    {book.cover ? <img src={book.cover} alt="" loading="lazy" /> : <span className="novel-local-fallback" />}
                    <strong>{book.title}</strong>
                    <small>{book.chapters.length} chapters</small>
                  </button>
                  <button
                    type="button"
                    className="icon-button"
                    aria-label={`Remove ${book.title} from this device`}
                    onClick={async () => {
                      await removeLocalBook(book.id);
                      setLocalBooks((current) => current.filter((entry) => entry.id !== book.id));
                    }}
                  >
                    <X size={14} />
                  </button>
                </li>
              ))}
            </ul>
          ) : null}
        </div>
      )}

      {!extensionOnly && (
        <details className="reading-options novel-sources" open={sourcesOpen} onToggle={(event) => setSourcesOpen((event.target as HTMLDetailsElement).open)}>
          <summary>Sources · choose what you read from</summary>
          <ul className="novel-source-list">
            {Object.entries(NOVEL_SOURCES).map(([id, site]) => (
              <li key={id}>
                <label>
                  <input
                    type="checkbox"
                    checked={isNovelSourceEnabled(id, disabledSources)}
                    onChange={() => setDisabledSources(toggleNovelSource(id))}
                  />
                  {site.label}
                </label>
              </li>
            ))}
            {repositories.flatMap((repository) => repository.plugins.map((plugin) => {
              const key = novelPluginKey(plugin);
              return (
                <li key={key}>
                  <label>
                    <input
                      type="checkbox"
                      checked={isNovelSourceEnabled(key, disabledSources)}
                      onChange={() => setDisabledSources(toggleNovelSource(key))}
                    />
                    {plugin.name} <small>plugin</small>
                  </label>
                </li>
              );
            }))}
          </ul>
          {disabledSources.length ? (
            <button type="button" className="button button-secondary" onClick={() => { enableAllNovelSources(); setDisabledSources([]); }}>
              Turn every source back on
            </button>
          ) : null}
        </details>
      )}

      <div className="reading-controls">
        <select className="reading-select" aria-label="Novel source" value={source} onChange={(event) => chooseSource(event.target.value as NovelSource | EcoNovelSource)}>
          {!extensionOnly && Object.entries(NOVEL_SOURCES)
            .filter(([id]) => isNovelSourceEnabled(id, disabledSources))
            .map(([id, site]) => <option key={id} value={id}>{site.label}</option>)}
          {extensions.map((entry) => (
            <option key={entry.key} value={`eco:${entry.key}`}>{entry.name} (extension)</option>
          ))}
          {repositories.flatMap((repository) => repository.plugins
            .filter((plugin) => isNovelSourceEnabled(novelPluginKey(plugin), disabledSources))
            .map((plugin) => (
              <option key={plugin.url} value={novelPluginKey(plugin)}>{plugin.name} (plugin)</option>
            )))}
        </select>
        {!extensionOnly && <details className="reading-options">
          <summary>Novel plugins</summary>
          <form
            className="novel-plugin-form"
            onSubmit={(event) => {
              event.preventDefault();
              const url = repositoryInput.trim();
              if (!/^https?:\/\//i.test(url)) {
                setRepositoryError('Paste the repository’s plugins.json link.');
                return;
              }
              setRepositoryError('');
              const next = [...new Set([url, ...repositoryUrls])];
              setRepositoryUrls(next);
              saveNovelRepositories(next);
              setRepositoryInput('');
            }}
          >
            <input
              value={repositoryInput}
              onChange={(event) => setRepositoryInput(event.target.value)}
              placeholder="https://…/plugins.json"
              aria-label="Novel plugin repository"
            />
            <button type="submit" className="button button-secondary">Add</button>
          </form>
          {repositoryError ? <p role="alert">{repositoryError}</p> : null}
          {repositoryUrls.length ? (
            <ul className="novel-plugin-list">
              {repositoryUrls.map((url) => (
                <li key={url}>
                  <span>{url.replace(/^https?:\/\//, '')}</span>
                  <button
                    type="button"
                    aria-label={`Remove ${url}`}
                    onClick={() => {
                      const next = repositoryUrls.filter((entry) => entry !== url);
                      setRepositoryUrls(next);
                      saveNovelRepositories(next);
                    }}
                  >
                    <X size={13} />
                  </button>
                </li>
              ))}
            </ul>
          ) : <p className="novel-plugin-hint">Add an LNReader-style plugins.json to read its books.</p>}
        </details>}
        {!extensionOnly && <details className="reading-options">
          <summary>Source directories</summary>
          <ReadingSourceDirectory repository="lnreader" readers={{ 'The Wandering Inn': () => chooseSource('wanderinginn') }} />
          <ReadingSourceDirectory repository="ireader" readers={{ 'Standard Ebooks': () => chooseSource('standardebooks') }} />
        </details>}
      </div>
      {loading && <p role="status">Loading novels…</p>}
      {error && <p role="alert">{error}</p>}
      {!loading && !error && !items.length && <p>No English novels found.</p>}
      <div className="novel-grid">
        {items.map((novel, index) => (
          <button type="button" key={novel.url} className="novel-card" onClick={() => openNovel(novel)}>
            <span className="novel-cover" aria-hidden="true"><Artwork src={novel.cover} alt={novel.title} priority={index < 2} /></span>
            <strong>{novel.title}</strong>
            {novel.author && <small>{novel.author}</small>}
            {/* Which source the title came from, the way VyseTV labels a row:
                a built-in reader by its name, a plugin by its own. */}
            {/* A card's own name is its title: the source is metadata, so it is
                kept out of the button's accessible name. */}
            <small className="novel-source-badge" aria-hidden="true">
              {novel.pluginKey
                ? pluginEntry?.name ?? 'Novel plugin'
                : novel.source
                  ? NOVEL_SOURCES[novel.source]?.label ?? novel.source
                  : novel.ecoKey
                    ? 'Extension'
                    : 'Source'}
            </small>
          </button>
        ))}
      </div>
      {hasMore && !loading && !error && <button type="button" className="button button-secondary" onClick={() => setPage(page + 1)}>Load more</button>}
      {selected && createPortal(
        <div className="novel-dialog" role="dialog" aria-modal="true" aria-label={selected.title}>
          <header>
            {chapter && <button type="button" className="icon-button" data-android-back onClick={() => setChapterIndex(null)} aria-label="Back to chapters"><ChevronLeft size={18} /></button>}
            <h2>{chapter?.title || selected.title}</h2>
            <button type="button" className="icon-button" data-android-back={chapter ? undefined : ''} onClick={() => setSelected(null)} aria-label="Close novel"><X size={18} /></button>
          </header>
          {chapter && chapterIndex !== null ? (
            <>
              <article ref={reader} className="novel-text" style={{ fontSize: `${zoom}rem` }}>
                {chapterError ? <p role="alert">{chapterError}</p> : paragraphs.length ? paragraphs.map((text, index) => <p key={index}>{text}</p>) : <p role="status">Loading chapter…</p>}
              </article>
              <footer>
                <button type="button" className="icon-button" disabled={chapterIndex === 0 && chapterPage === 1}
                  onClick={() => {
                    if (chapterIndex > 0) setChapterIndex(chapterIndex - 1);
                    else if (chapterPage > 1) { pendingEdge.current = 'last'; setChapterPage(chapterPage - 1); }
                  }} aria-label="Previous chapter"><ChevronLeft size={18} /></button>
                <ReaderZoomControls zoom={zoom} onChange={setZoom} />
                <button type="button" className="icon-button" disabled={chapterIndex === chapters.length - 1 && chapterPage === chapterPages}
                  onClick={() => {
                    if (chapterIndex < chapters.length - 1) setChapterIndex(chapterIndex + 1);
                    else if (chapterPage < chapterPages) { pendingEdge.current = 'first'; setChapterPage(chapterPage + 1); }
                  }} aria-label="Next chapter"><ChevronRight size={18} /></button>
              </footer>
            </>
          ) : (
            <div className="novel-list novel-chapters">
              {chapterError ? <p role="alert">{chapterError}</p> : !chapters.length && <p role="status">Loading chapters…</p>}
              {resume >= 0 && <button type="button" className="button button-primary" onClick={() => setChapterIndex(resume)}>Resume {chapters[resume].title}</button>}
              {chapterPages > 1 && <div className="novel-chapter-pages">
                <button type="button" className="button button-secondary" disabled={chapterPage === 1} onClick={() => setChapterPage(chapterPage - 1)}>Previous group</button>
                <span>{chapterPage} / {chapterPages}</span>
                <button type="button" className="button button-secondary" disabled={chapterPage >= chapterPages} onClick={() => setChapterPage(chapterPage + 1)}>Next group</button>
              </div>}
              {chapters.map((entry, index) => (
                <button type="button" key={entry.url} className="button button-secondary" onClick={() => setChapterIndex(index)}>{entry.title}</button>
              ))}
            </div>
          )}
        </div>, document.body,
      )}
    </div>
  );
}
