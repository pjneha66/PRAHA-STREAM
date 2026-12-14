import { describe, expect, it } from 'vitest';
import {
  RADIO_CATEGORIES, dedupeStations, isPlaylistUrl, parsePlaylistUrls,
  parseRadioBrowserJson, parseSomafmJson, pickBestStream, type RadioStation,
} from '../services/radioService';
import { radioStationFromUrl } from '../services/radioLibrary';
import { MANGA_SITES, isMangaSitePorted, mangaSitesByLanguage, sitesByEngine } from '../services/mangaSites';
import { isShortsCatalog } from '../services/shortsService';

const somafmBody = JSON.stringify({
  channels: [
    {
      id: 'groovesalad', title: 'Groove Salad', genre: 'ambient|chill', listeners: 900,
      description: 'A nicely chilled plate of ambient beats.',
      lastPlaying: 'Some Artist - Some Track',
      playlists: [
        { url: 'https://ice1.somafm.com/groovesalad-128-mp3', format: 'mp3', quality: 'high' },
        { url: 'https://ice1.somafm.com/groovesalad-256-mp3', format: 'mp3', quality: 'highest' },
        { url: 'https://ice1.somafm.com/groovesalad-128-aac', format: 'aac', quality: 'high' },
      ],
    },
    { id: 'dronezone', title: 'Drone Zone', genre: 'ambient', listeners: 1200, playlists: [] },
    { id: '', title: 'no id' },
    { id: 'good', title: '' },
  ],
});

describe('radio, ported from VyseTV', () => {
  it('keeps the reference category rail, in order', () => {
    // The same thirteen browse tabs as VyseTV's `RadioCategory`, plus the three
    // personal ones the library answers.
    expect(RADIO_CATEGORIES.map((entry) => entry.id)).toEqual([
      'featured', 'somafm', 'anime', 'lofi', 'synthwave', 'jazz', 'electronic',
      'rock', 'classical', 'news', 'top', 'favorites', 'recents', 'custom',
    ]);
    expect(RADIO_CATEGORIES.find((entry) => entry.id === 'somafm')?.label).toBe('SomaFM');
  });

  it('parses SomaFM channels and picks the best playlist per channel', () => {
    const stations = parseSomafmJson(somafmBody);
    // The two channels without a title or an id are dropped, not listed blank.
    expect(stations.map((station) => station.id)).toEqual(['somafm:dronezone', 'somafm:groovesalad']);
    const groove = stations[1];
    expect(groove.name).toBe('SomaFM: Groove Salad');
    // 256 kbps mp3 scores above 128 aac: highest quality, widest codec.
    expect(groove.playlistUrl).toBe('https://ice1.somafm.com/groovesalad-256-mp3');
    expect(groove.codec).toBe('mp3');
    expect(groove.bitrate).toBe(256);
    expect(groove.genre).toBe('ambient · chill');
    expect(groove.tags).toEqual(['ambient', 'chill']);
    expect(groove.source).toBe('somafm');
    // Loudest first, which is how the reference sorts the channel list.
    expect(stations[0].listeners).toBe(1200);
  });

  it('falls back to a .pls when a channel lists no playlist', () => {
    const [doctor] = parseSomafmJson(somafmBody);
    expect(doctor.playlistUrl).toBe('https://somafm.com/dronezone.pls');
    expect(doctor.streamUrl).toBe('https://ice1.somafm.com/dronezone-128-mp3');
  });

  it('drops Radio Browser stations that are marked broken', () => {
    const body = JSON.stringify([
      { stationuuid: 'a', name: 'Good', url_resolved: 'https://x/a.mp3', lastcheckok: 1, tags: 'jazz,swing', votes: 4 },
      { stationuuid: 'b', name: 'Broken', url_resolved: 'https://x/b.mp3', lastcheckok: 0 },
      { stationuuid: 'c', name: '', url_resolved: 'https://x/c.mp3', lastcheckok: 1 },
      { stationuuid: 'd', name: 'No URL', url_resolved: '', url: '' },
    ]);
    const stations = parseRadioBrowserJson(body);
    expect(stations.map((station) => station.name)).toEqual(['Good']);
    expect(stations[0].id).toBe('rb:a');
    expect(stations[0].genre).toBe('jazz · swing');
    expect(stations[0].stationUuid).toBe('a');
    expect(stations[0].source).toBe('radiobrowser');
  });

  it('reads a .pls by file order and an .m3u by line, and prefers HTTPS', () => {
    const pls = ['[playlist]', 'File2=https://x/two.mp3', 'File1=https://x/one.mp3', 'Title1=One'].join('\n');
    expect(parsePlaylistUrls(pls)).toEqual(['https://x/one.mp3', 'https://x/two.mp3']);

    const m3u = ['#EXTM3U', '#EXTINF:-1,Station', 'http://x/plain.mp3', 'https://x/secure.mp3'].join('\n');
    expect(parsePlaylistUrls(m3u)).toEqual(['http://x/plain.mp3', 'https://x/secure.mp3']);
    // HTTPS first so Android's cleartext limit never blocks a station.
    expect(pickBestStream(parsePlaylistUrls(m3u))).toBe('https://x/secure.mp3');
    expect(pickBestStream([])).toBeNull();
  });

  it('knows a playlist from a stream, and .m3u8 is HLS', () => {
    expect(isPlaylistUrl('https://x/a.pls')).toBe(true);
    expect(isPlaylistUrl('https://x/a.m3u?token=1')).toBe(true);
    // An HLS playlist plays as it is — mpv and the web view both read it.
    expect(isPlaylistUrl('https://x/a.m3u8')).toBe(false);
    expect(isPlaylistUrl('https://x/a.mp3')).toBe(false);
  });

  it('dedupes a station listed twice and one stream under two names', () => {
    const station = (id: string, url: string): RadioStation => ({
      id, name: id, streamUrl: url, genre: '', tags: [], country: '', countryCode: '',
      codec: '', bitrate: 0, source: 'radiobrowser',
    });
    const out = dedupeStations([
      station('a', 'https://x/same.mp3'),
      station('a', 'https://x/other.mp3'),
      station('b', 'https://x/same.mp3/'),
      station('c', 'https://x/same.mp3'),
      station('d', 'https://x/fresh.mp3'),
    ]);
    expect(out.map((entry) => entry.id)).toEqual(['a', 'd']);
  });

  it('turns a pasted stream into a station, and refuses a non-URL', () => {
    const station = radioStationFromUrl('https://stream.example.org/live.mp3');
    expect(station?.name).toBe('stream.example.org');
    expect(station?.source).toBe('custom');
    expect(radioStationFromUrl('https://s.example/r', 'My Radio')?.name).toBe('My Radio');
    expect(radioStationFromUrl('magnet:?xt=urn:btih:abc')).toBeNull();
    expect(radioStationFromUrl('')).toBeNull();
  });
});

describe('the VyseTV manga roster', () => {
  it('holds every site once, with a base and an engine', () => {
    expect(MANGA_SITES.length).toBeGreaterThan(250);
    const ids = MANGA_SITES.map((site) => site.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const site of MANGA_SITES) {
      expect(site.name.trim()).not.toBe('');
      expect(site.base).toMatch(/^https:\/\//);
      expect(site.engine).not.toBe('');
    }
  });

  it('carries the reference bases for the sites that name themselves', () => {
    const byName = (name: string) => MANGA_SITES.find((site) => site.name === name);
    expect(byName('MangaDex')?.base).toBe('https://mangadex.org');
    expect(byName('MANGA Plus')?.base).toBe('https://mangaplus.shueisha.co.jp');
    expect(byName('MangaKatana')?.base).toBe('https://mangakatana.com');
    expect(byName('Flame Comics')?.base).toBe('https://flamecomics.xyz');
  });

  it('says which engines PRAHA can read, and does not claim the rest', () => {
    // Madara and Themesia are the two biggest families in the roster, and both
    // are parsed now (`services/mangaEngines.ts`).
    expect(isMangaSitePorted({ id: 'x', engine: 'MangaDex', name: 'x', base: 'https://x', lang: 'en' })).toBe(true);
    expect(isMangaSitePorted({ id: 'x', engine: 'Madara', name: 'x', base: 'https://x', lang: 'en' })).toBe(true);
    expect(sitesByEngine('Madara').length).toBeGreaterThan(50);
    expect(sitesByEngine('Themesia').length).toBeGreaterThan(30);
    // MangaHubSite came with its GraphQL key and its sealed page list.
    expect(isMangaSitePorted({ id: 'x', engine: 'MangaHubSite', name: 'x', base: 'https://x', lang: 'en' })).toBe(true);
    // MANGA Plus is the last family, and it is parsed too.
    expect(isMangaSitePorted({ id: 'x', engine: 'MangaPlus', name: 'x', base: 'https://x', lang: 'en' })).toBe(true);
    expect(sitesByEngine('MangaPlus').length).toBe(1);
  });

  it('groups the roster by language with English first', () => {
    const groups = mangaSitesByLanguage();
    expect(groups[0].lang).toBe('en');
    expect(groups.reduce((total, group) => total + group.sites.length, 0)).toBe(MANGA_SITES.length);
  });
});

describe('shorts catalogs', () => {
  it('marks a catalog by its id or its name, never by its type', () => {
    // The VyseTV example's own catalog: type series, id pdshorts.
    expect(isShortsCatalog({ id: 'pdshorts', name: 'Silent shorts' })).toBe(true);
    expect(isShortsCatalog({ id: 'shorts', name: 'Anything' })).toBe(true);
    expect(isShortsCatalog({ id: 'pdshorts', name: undefined })).toBe(true);
    // Every series catalog is not a shorts catalog.
    expect(isShortsCatalog({ id: 'top', name: 'Popular' })).toBe(false);
  });
});

describe('shorts, in VyseTV’s own contract', () => {
  it('takes a catalog of type shorts, whatever it is called', async () => {
    const { isShortsCatalog } = await import('../services/shortsService');
    expect(isShortsCatalog({ id: 'dramas', name: 'Short dramas', type: 'shorts' })).toBe(true);
    // A Stremio catalog keeps its own type: the name is all it can offer.
    expect(isShortsCatalog({ id: 'pdshorts', name: 'Silent shorts', type: 'series' })).toBe(true);
    expect(isShortsCatalog({ id: 'top', name: 'Popular', type: 'series' })).toBe(false);
  });

  it('asks a plugin for a short drama the way the reference does', async () => {
    const { SHORTS_QUERY } = await import('../services/shortsService');
    // The type a plugin understands is `tv`; `isShorts` is what marks it.
    expect(SHORTS_QUERY).toEqual({ type: 'tv', isShorts: true });
  });

  it('reads a plugin’s shorts catalogs, by its types or by a catalog’s', async () => {
    const { pluginShortsCatalogs } = await import('../services/shortsService');
    const catalog = (id: string, name: string, type: string) =>
      ({ id, name, type, genres: [], search: false, searchOnly: false, genreRequired: false });
    const declared = pluginShortsCatalogs({
      name: 'Drama repo',
      types: ['shorts'],
      catalogs: [catalog('new', 'New dramas', 'shorts')],
    });
    expect(declared.map((entry) => entry.title)).toEqual(['New dramas']);
    expect(declared[0].catalog.type).toBe('shorts');

    const byCatalog = pluginShortsCatalogs({
      name: 'Mixed repo',
      types: ['movie', 'tv'],
      catalogs: [catalog('clips', 'Clips', 'shorts'), catalog('films', 'Films', 'movie')],
    });
    expect(byCatalog.map((entry) => entry.title)).toEqual(['Clips']);
    expect(pluginShortsCatalogs({ name: 'Films', types: ['movie'], catalogs: [catalog('f', 'Films', 'movie')] })).toEqual([]);
  });
});

describe('shorts from an extension, not from a catalog name', () => {
  it('lists a plugin’s shorts catalog through its own types', async () => {
    const { shortsCatalogs } = await import('../services/shortsService');
    const catalog = (id: string, name: string, type: string) =>
      ({ id, name, type, genres: [], search: false, searchOnly: false, genreRequired: false });
    const addon = {
      manifestUrl: 'https://repo.example/repo.json',
      enabled: true,
      installedAt: 0,
      updatedAt: 0,
      manifest: {
        id: 'repo', name: 'Drama repo', version: '1.0.0', types: ['movie'],
        resources: [{ name: 'catalog', types: ['movie'] }],
        catalogs: [{ type: 'movie', id: 'films', name: 'Films' }],
      },
      // A plugin repository: the entries are what carry `types`.
      plugins: [{ name: 'Shorts', types: ['shorts'], catalogs: [catalog('new', 'New dramas', 'movie')] }],
    } as unknown as Parameters<typeof shortsCatalogs>[0][number];

    const rows = shortsCatalogs([addon]);
    expect(rows.map((row) => row.title)).toEqual(['New dramas']);
    // The row asks for shorts, not for the type the catalog was written as.
    expect(rows[0].catalog.type).toBe('shorts');
  });

  it('lists a repository’s own shorts beside its plugins’, each once', async () => {
    const { shortsCatalogs } = await import('../services/shortsService');
    const catalog = (id: string, name: string, type = 'movie') =>
      ({ id, name, type, genres: [], search: false, searchOnly: false, genreRequired: false });
    const base = {
      enabled: true, installedAt: 0, updatedAt: 0,
      manifest: {
        id: 'repo', name: 'Drama repo', version: '1.0.0', types: ['movie', 'shorts'],
        resources: [{ name: 'catalog', types: ['movie', 'shorts'] }],
        // Its own shorts catalogs sit beside the plugins' — and one of them
        // carries the same id as a plugin's, so it is the same row.
        catalogs: [catalog('pdshorts', 'Silent shorts'), catalog('shortsnew', 'New dramas')],
      },
      plugins: [{ name: 'Shorts', types: ['shorts'], catalogs: [catalog('shortsnew', 'New dramas')] }],
    };
    const second = {
      ...base,
      manifestUrl: 'https://repo.example/second.json',
      manifest: { ...base.manifest, id: 'second', name: 'Second repo' },
      plugins: [],
    };
    const rows = shortsCatalogs([base, second] as unknown as Parameters<typeof shortsCatalogs>[0]);
    // All of them, from every addon that is on, once each.
    expect(rows.map((row) => `${row.addon.manifest.name}:${row.title}`)).toEqual([
      'Drama repo:New dramas',
      'Drama repo:Silent shorts',
      'Second repo:Silent shorts',
      'Second repo:New dramas',
    ]);
  });

  it('still reads a Stremio catalog that only says shorts in its name', async () => {
    const { shortsCatalogs } = await import('../services/shortsService');
    const addon = {
      manifestUrl: 'https://addon.example/manifest.json',
      enabled: true,
      installedAt: 0,
      updatedAt: 0,
      manifest: {
        id: 'pd', name: 'PD', version: '1.0.0', types: ['series'],
        resources: ['catalog'],
        catalogs: [{ type: 'series', id: 'pdshorts', name: 'Silent shorts' }],
      },
    } as unknown as Parameters<typeof shortsCatalogs>[0][number];
    expect(shortsCatalogs([addon]).map((row) => row.title)).toEqual(['Silent shorts']);
  });
});
