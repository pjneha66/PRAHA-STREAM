import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  clearNovelPluginCache, loadNovelRepository, novelBook, novelChapterPage,
  novelChapterText, novelDetails, novelPluginFromKey, novelPluginKey,
  parseNovelPluginList, popularNovels, resolveNovelPluginUrl, searchNovels,
} from '../services/novelPlugins';
import { pluginFetch } from '../services/pluginTransport';

// The repository and its scripts go through the guarded transport, which is
// where the public-address check lives — so that is what a test stands in for.
vi.mock('../services/pluginTransport', () => ({ pluginFetch: vi.fn() }));
vi.mock('../services/pluginRuntime', () => ({
  runPluginEntry: vi.fn(),
}));
import { runPluginEntry } from '../services/pluginRuntime';

const repoUrl = 'https://read.example/plugins.json';
const scriptUrl = 'https://read.example/plugins/novels.js';

const plugin = {
  id: 'novels', name: 'My Novels', site: 'https://read.example',
  url: scriptUrl, lang: 'English', version: '1.0.0',
};

// `pluginFetch` answers `{ status, url, headers, text }`, not a Response.
const answer = (text: string) => ({ status: 200, url: repoUrl, headers: {}, text });

describe('novel plugins, the LNReader format', () => {
  beforeEach(() => {
    // Every ask downloads the script first; the one made for a book list only
    // reads it, so the body itself is the sandbox's business, not this test's.
    vi.mocked(pluginFetch).mockResolvedValue(answer('module.exports = {};'));
  });

  afterEach(() => {
    vi.mocked(pluginFetch).mockReset();
    vi.mocked(runPluginEntry).mockReset();
    clearNovelPluginCache();
  });

  it('reads a list written as a bare array, and one wrapped in {plugins}', () => {
    const bare = parseNovelPluginList([{ id: 'a', name: 'A', url: 'plugins/a.js', site: 'https://a' }]);
    expect(bare).toHaveLength(1);
    const wrapped = parseNovelPluginList({ plugins: [{ id: 'b', name: 'B', url: 'plugins/b.js' }] });
    expect(wrapped.map((entry) => entry.id)).toEqual(['b']);
    // A row without a script, a name or an id cannot be run or shown.
    expect(parseNovelPluginList([{ id: 'c' }, { name: 'D', url: 'd.js' }])).toEqual([]);
  });

  it('resolves a script path against the list’s own address', () => {
    expect(resolveNovelPluginUrl(repoUrl, 'plugins/novels.js')).toBe(scriptUrl);
    expect(resolveNovelPluginUrl(repoUrl, 'https://cdn.example/n.js')).toBe('https://cdn.example/n.js');
  });

  it('loads a repository: the list, then each script at its absolute URL', async () => {
    vi.mocked(pluginFetch).mockResolvedValue(answer(JSON.stringify([
      { id: 'novels', name: 'My Novels', url: 'plugins/novels.js', site: 'https://read.example' },
    ])));
    const repository = await loadNovelRepository(repoUrl);
    expect(repository.plugins[0].url).toBe(scriptUrl);
    expect(repository.repoUrl).toBe(repoUrl);
  });

  it('turns a book into one with an absolute cover, and drops a rowless one', () => {
    const book = novelBook({ path: '/b/1', name: 'Book', cover: '/c.jpg' }, 'https://read.example');
    expect(book?.cover).toBe('https://read.example/c.jpg');
    // A protocol-relative cover keeps its protocol.
    expect(novelBook({ path: '/b', name: 'B', cover: '//cdn.x/c.jpg' }, 'https://read.example')?.cover)
      .toBe('https://cdn.x/c.jpg');
    expect(novelBook({ name: 'No path' }, 'https://read.example')).toBeNull();
    expect(novelBook({ path: '/b' }, 'https://read.example')).toBeNull();
  });

  it('asks popularNovels with the page and its options, and maps the books', async () => {
    vi.mocked(runPluginEntry).mockResolvedValue({
      value: [{ path: '/b/1', name: 'First' }, { path: '/b/1', name: 'Again' }],
      log: [],
    });
    const books = await popularNovels(plugin, 2, { latest: true });
    expect(books.map((book) => book.name)).toEqual(['First']);
    expect(vi.mocked(runPluginEntry).mock.calls[0][2]).toBe('popularNovels');
    expect(vi.mocked(runPluginEntry).mock.calls[0][3]).toEqual([2, { showLatestNovels: true, filters: {} }]);
  });

  it('ranks a search by relevance and asks searchNovels positionally', async () => {
    vi.mocked(runPluginEntry).mockResolvedValue({
      value: [{ path: '/x', name: 'Other' }, { path: '/y', name: 'The Moonstone' }],
      log: [],
    });
    const books = await searchNovels(plugin, 'moonstone');
    expect(books[0].name).toBe('The Moonstone');
    expect(vi.mocked(runPluginEntry).mock.calls[0][3]).toEqual(['moonstone', 1]);
  });

  it('reads details: the chapters, the genres and the page count', async () => {
    vi.mocked(runPluginEntry).mockResolvedValue({
      value: {
        name: 'Book', path: '/b/1', author: 'Wilkie Collins', summary: 'A diamond.',
        genres: 'Mystery, Classic', status: 'Completed', totalPages: 3,
        chapters: [{ path: '/c/1', name: 'Chapter 1', chapterNumber: 1 }, { path: '/c/1', name: 'Again' }],
      },
      log: [],
    });
    const details = await novelDetails(plugin, '/b/1');
    expect(details.chapters).toHaveLength(1);
    expect(details.genres).toEqual(['Mystery', 'Classic']);
    expect(details.totalPages).toBe(3);
    expect(details.author).toBe('Wilkie Collins');
  });

  it('asks parsePage only for pages after the first, and parseChapter for the text', async () => {
    vi.mocked(runPluginEntry).mockResolvedValue({ value: { chapters: [{ path: '/c/9', name: 'Nine' }] }, log: [] });
    expect(await novelChapterPage(plugin, '/b/1', 1)).toEqual([]);
    expect(vi.mocked(runPluginEntry)).not.toHaveBeenCalled();
    const page = await novelChapterPage(plugin, '/b/1', 2);
    expect(page.map((chapter) => chapter.path)).toEqual(['/c/9']);

    vi.mocked(runPluginEntry).mockResolvedValue({ value: '<p>Text</p>', log: [] });
    expect(await novelChapterText(plugin, '/c/9')).toBe('<p>Text</p>');
  });

  it('keeps the store the worker hands back, and sends it again next run', async () => {
    vi.mocked(runPluginEntry).mockResolvedValue({ value: [], log: [], storage: { mirror: 'https://b.example' } });
    await popularNovels(plugin, 1);
    const firstOptions = vi.mocked(runPluginEntry).mock.calls[0][4] as { storage?: Record<string, unknown> };
    // Nothing is stored for this plugin yet, so it is handed an empty store.
    expect(firstOptions.storage).toBeUndefined();

    vi.mocked(runPluginEntry).mockResolvedValue({ value: [], log: [] });
    await popularNovels(plugin, 1);
    const secondOptions = vi.mocked(runPluginEntry).mock.calls[1][4] as { storage?: Record<string, unknown> };
    expect(secondOptions?.storage).toEqual({ mirror: 'https://b.example' });
  });

  it('finds a plugin back by the picker’s id', async () => {
    const repository = { repoUrl, plugins: [plugin] };
    expect(novelPluginFromKey(novelPluginKey(plugin), [repository])?.id).toBe('novels');
    expect(novelPluginFromKey('plugin:https://other/x.js', [repository])).toBeNull();
  });
});
