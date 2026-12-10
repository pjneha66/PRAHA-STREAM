import type { AppSettings, DiscoverFilters, HomeCatalog, ImdxSettings, InstalledAddon, PlayerSettings, UserProfile } from '../types';
import { normalizePlayerEngine } from '../services/playerSelection';
import { normalizeNightMode } from '../services/playbackTuning';

/** Empty starting point for the TMDB-driven home screen. */
export const EMPTY_HOME_CATALOG: HomeCatalog = { hero: [], trending: [], movies: [], series: [], topRated: [] };

/**
 * PRAHA ships no catalog of its own. Every title on the home screen, in
 * discover, and in search comes from TMDB (metadata) and the sources you
 * install (streams). The only default below is the Cinemeta metadata addon.
 */
export const CINEMETA_ADDON: InstalledAddon = {
  manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
  enabled: true,
  installedAt: Date.now(),
  updatedAt: Date.now(),
  manifest: {
    id: 'org.stremio.cinemeta',
    name: 'Cinemeta',
    description: 'Metadata and catalogs for movies and series.',
    version: '3.0.0',
    logo: 'https://www.stremio.com/website/stremio-logo-small.png',
    types: ['movie', 'series'],
    resources: [
      { name: 'catalog', types: ['movie', 'series'] },
      { name: 'meta', types: ['movie', 'series'], idPrefixes: ['tt'] },
    ],
    catalogs: [
      { type: 'movie', id: 'top', name: 'Popular movies', extra: [{ name: 'genre' }, { name: 'skip' }, { name: 'search' }] },
      { type: 'series', id: 'top', name: 'Popular series', extra: [{ name: 'genre' }, { name: 'skip' }, { name: 'search' }] },
    ],
  },
};

export const DEFAULT_PROFILE: UserProfile = {
  id: 'default',
  name: 'Main Profile',
  avatarColor: '#e50914',
  avatarIcon: 'classic',
  isKids: false,
  createdAt: Date.now(),
};

export const DEFAULT_DISCOVER_FILTERS: DiscoverFilters = {
  type: 'all',
  source: 'all',
  genre: 'all',
  year: 'all',
  minRating: 0,
  sortBy: 'popularity.desc',
  language: 'all',
};

/** mpvRx-style player defaults. Everything is user-adjustable in Settings → Player. */
export const DEFAULT_PLAYER_SETTINGS: PlayerSettings = {
  // mpv is the first-choice engine on Android; see services/playerSelection.
  playerEngine: 'mpv',
  theme: 'mpvrx',
  seekStep: 10,
  oscTimeout: 2600,
  subtitleSize: 100,
  subtitleColor: '#ffffff',
  subtitleOffset: 0,
  subtitleBgOpacity: 55,
  subtitleBgColor: '#000000',
  subtitleOutline: 'medium',
  subtitlePosition: 'bottom',
  stats: false,
  gestures: true,
  volume: 100,
  speed: 1,
  brightness: 100,
  autoNextEpisode: true,
  landscapeLock: true,
  skipIntro: true,
  nightMode: 'off',
  bufferTuning: false,
  bufferMinSec: 15,
  bufferMaxSec: 45,
  bufferStartSec: 5,
  bufferRebufferSec: 3,
  bufferBackSec: 10,
  bufferCacheMb: 0,
};

export const DEFAULT_SUBTITLE_SETTINGS: Pick<
  PlayerSettings,
  'subtitleSize' | 'subtitleColor' | 'subtitleOffset' | 'subtitleBgOpacity' | 'subtitleBgColor' | 'subtitleOutline' | 'subtitlePosition'
> = {
  subtitleSize: 100,
  subtitleColor: '#ffffff',
  subtitleOffset: 0,
  subtitleBgOpacity: 55,
  subtitleBgColor: '#000000',
  subtitleOutline: 'medium',
  subtitlePosition: 'bottom',
};

/** Optional IMDb-style metadata from Tiffara's IMDx API. TMDB stays the primary catalog. */
export const DEFAULT_IMDX_SETTINGS: ImdxSettings = {
  enabled: false,
  baseUrl: 'https://api.tiffara.com',
  apiKey: '',
};

export const DEFAULT_SETTINGS: AppSettings = {
  autoplay: true,
  compactCards: false,
  reduceMotion: false,
  preferredLanguage: 'en',
  accent: 'graphite',
  tmdbApiKey: '',
  tmdbEnrichment: { enabled: true, trailers: true, artwork: true, basicInfo: true, details: true, credits: true, episodes: true, seasonPosters: true, recommendations: true },
  imdx: DEFAULT_IMDX_SETTINGS,
  debrid: {
    provider: 'none',
    apiKey: '',
  },
  sync: {
    traktClientId: '',
    traktToken: '',
    simklClientId: '',
    simklToken: '',
  },
  mdblist: {
    apiKey: '',
  },
  dpadNavigation: false,
  askProfileOnStartup: true,
  preferNativeProxy: true,
  nsfw: 'off',
  dnsProvider: 'system',
  dnsFallback: true,
  vpnEnabled: false,
  vpnDnsServer: '1.1.1.1',
  player: DEFAULT_PLAYER_SETTINGS,
};

/** Ensure older saved settings smoothly merge new defaults. */
export function normalizeSettings(raw: Partial<AppSettings> | null | undefined): AppSettings {
  const base = raw || {};
  return {
    ...DEFAULT_SETTINGS,
    ...base,
    tmdbEnrichment: { ...DEFAULT_SETTINGS.tmdbEnrichment, ...(base.tmdbEnrichment || {}) },
    debrid: {
      ...DEFAULT_SETTINGS.debrid,
      ...(base.debrid || {}),
    },
    sync: {
      ...DEFAULT_SETTINGS.sync,
      ...(base.sync || {}),
    },
    mdblist: {
      apiKey: typeof (base.mdblist || {}).apiKey === 'string' ? (base.mdblist || {}).apiKey as string : '',
    },
    imdx: {
      ...DEFAULT_IMDX_SETTINGS,
      ...(base.imdx || {}),
      enabled: Boolean((base.imdx || {}).enabled),
      baseUrl: typeof (base.imdx || {}).baseUrl === 'string' && ((base.imdx || {}).baseUrl as string).trim()
        ? (base.imdx || {}).baseUrl as string
        : DEFAULT_IMDX_SETTINGS.baseUrl,
      apiKey: typeof (base.imdx || {}).apiKey === 'string' ? (base.imdx || {}).apiKey as string : '',
    },
    player: {
      ...DEFAULT_PLAYER_SETTINGS,
      ...(base.player || {}),
      // Coerced, not just merged: an unknown value from an old or hand-edited
      // settings file must mean "mpv", and an explicit media3/web must survive.
      playerEngine: normalizePlayerEngine((base.player || {}).playerEngine),
      nightMode: normalizeNightMode((base.player || {}).nightMode),
      bufferTuning: (base.player || {}).bufferTuning === true,
    },
    dnsProvider: base.dnsProvider && ['system', 'cloudflare', 'google', 'adguard', 'quad9'].includes(base.dnsProvider) ? base.dnsProvider : DEFAULT_SETTINGS.dnsProvider,
    dnsFallback: typeof base.dnsFallback === 'boolean' ? base.dnsFallback : DEFAULT_SETTINGS.dnsFallback,
    nsfw: base.nsfw === 'on' || base.nsfw === 'only' || base.nsfw === 'off'
      ? base.nsfw
      : DEFAULT_SETTINGS.nsfw,
  };
}
