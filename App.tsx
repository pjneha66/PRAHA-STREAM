import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { CheckCircle2, CircleAlert, Info, X } from 'lucide-react';
import Navigation from './components/Navigation';
import HomeView from './components/HomeView';
import EmbedModal from './components/EmbedModal';
import DiscoverView from './components/DiscoverView';
import LibraryView from './components/LibraryView';
import { readingKey, type ReadingEntry } from './services/readingLibrary';
import ExtensionsView from './components/ExtensionsView';
import CloudStreamView from './components/CloudStreamView';
import CollectionsView from './components/CollectionsView';
import ExploreView from './components/ExploreView';
import AnimeView from './components/AnimeView';
import SankaExplorer from './components/SankaExplorer';
import MangaView from './components/MangaView';
import ReadingExtensionPicker from './components/ReadingExtensionPicker';
import NovelsView from './components/NovelsView';
import AudiobooksView from './components/AudiobooksView';
import CalendarView from './components/CalendarView';
import BooksView from './components/BooksView';
import MusicView from './components/MusicView';
import { MusicPlayerProvider } from './components/music/MusicPlayerProvider';
import MusicPlayerBar from './components/music/MusicPlayerBar';
import NowPlayingSheet from './components/music/NowPlayingSheet';
import LiveTvView from './components/LiveTvView';
import FlowView from './components/FlowView';
import ProfilePicker from './components/ProfilePicker';
import PersonModal from './components/PersonModal';
import SettingsView from './components/SettingsView';
import DetailsModal from './components/DetailsModal';
import SourceModal from './components/SourceModal';
import UpdateModal from './components/UpdateModal';
import { usePersistentState } from './hooks/usePersistentState';
import { useSpatialNavigation } from './hooks/useSpatialNavigation';
import {
  CINEMETA_ADDON, DEFAULT_DISCOVER_FILTERS, DEFAULT_PROFILE, DEFAULT_SETTINGS,
  EMPTY_HOME_CATALOG, normalizeSettings,
} from './data/defaults';
import { fetchStremioCatalog, fetchStremioManifest, findStremioStreams, searchStremioAddons } from './services/stremioService';
import * as metaAddons from './services/metaAddons';
import * as pluginCatalogs from './services/pluginCatalogs';
import { findNuvioStreams } from './services/nuvioService';
import { confirmAdultMode, effectiveNsfwMode, setNsfwContext } from './services/nsfwGate';
import { tmdbService } from './services/tmdbService';
import type { JellyfinSnapshot } from './services/jellyfinService';
import { animeService } from './services/animeService';
import { imdxService } from './services/imdxService';
import { DEFAULT_HOME_ROWS, normalizeHomeRows, readHomeCache, writeHomeCache } from './services/homeCache';
import type { HomeRowSettings } from './services/homeCache';
import { configureAppDns, exitAndroidApp, exportBackupFile, getNativeAppVersion, isAndroidApp, nativeVlcStop, prahaRpc } from './services/androidBridge';
import { createBackupBundle, scrobbleWatchProgress, validateAndParseBackup } from './services/backupSyncService';
import { checkForUpdates, type UpdateInfo } from './services/autoUpdateService';
import { mdblistConfigured, syncMdblistWatchlist } from './services/mdblist';
import { OctaveMusicService, type MusicTrack } from './services/musicService';
import { noteSearchTerm } from './services/searchHistory';
import { hashPin, verifyPin, isPbkdf2Hash } from './services/profilePin';
import { ARCHIVE_COLLECTIONS, BooksService, type BookItem } from './services/archiveService';
import { buildIptvPlayback, IptvZapStore, type IptvPlayback } from './services/iptvService';
import { loadTitle, onDetailsRequested } from './services/cloudstreamService';
import { sourceKey } from './services/sourcePreferences';
import { applyPlaybackTuning } from './services/playbackTuning';
import {
  APP_VERSION,
  AppSettings, AppView, CloudStreamSearchItem, DiscoverFilters, HomeCatalog, InstalledAddon,
  LibraryStatus, MediaItem, NuvioRepository, PlayerSettings, PluginRepository, ProfileAvatarIcon, StreamResult, ToastMessage,
  UserProfile, WatchProgress, PrahaBackupBundle,
} from './types';

const SESSION_PROFILE_KEY = 'praha.v2.session-profile-picked';

const VideoDownloadsView = React.lazy(() => import('./components/VideoDownloadsView'));
const DubStudioView = React.lazy(() => import('./components/DubStudioView'));
const TelegramView = React.lazy(() => import('./components/TelegramView'));
const ShortsView = React.lazy(() => import('./components/ShortsView'));
const RadioView = React.lazy(() => import('./components/RadioView'));
const PlayerModal = React.lazy(() => import('./components/PlayerModal'));
// The dedicated live-channel player, a port of VyseTV's `LiveTvPlayerPage`.
// Loaded like `PlayerModal`, so neither is in the first bundle.
const LiveTvPlayer = React.lazy(() => import('./components/player/LiveTvPlayer'));

const VALID_VIEWS: AppView[] = ['home', 'livetv', 'anime', 'sanka', 'manga', 'music', 'audiobooks', 'books', 'novels', 'discover', 'flow', 'library', 'explore', 'collections', 'cloudstream', 'extensions', 'settings', 'video-downloads', 'dubbing', 'telegram', 'calendar', 'shorts', 'radio'];

function parseHashView(): AppView {
  if (typeof window === 'undefined') return 'home';
  const hash = window.location.hash.replace(/^#\/?/, '').split('?')[0];
  if (hash === 'reading') return 'manga';
  const raw = hash as AppView;
  return VALID_VIEWS.includes(raw) ? raw : 'home';
}

const uniqueMedia = (items: MediaItem[]) => {
  const seen = new Set<string>();
  return items.filter((item) => {
    const key = `${item.title.toLowerCase().replace(/[^a-z0-9]/g, '')}-${item.year || ''}`;
    if (!item.id || seen.has(key)) return false;
    seen.add(key);
    return true;
  });
};

type LoadState = 'idle' | 'loading' | 'ready' | 'error';

interface SourceRequest {
  media: MediaItem;
  season?: number;
  episode?: number;
  episodeTitle?: string;
  retryStream?: StreamResult;
}

function matchesPlayback(entry: WatchProgress, { media, season, episode }: SourceRequest) {
  return entry.media.id === media.id &&
    (media.type !== 'series' || (entry.season === season && entry.episode === episode));
}

interface ActivePlayerState {
  media: MediaItem;
  stream: StreamResult;
  season?: number;
  episode?: number;
  episodeTitle?: string;
  initialTime?: number;
  alternatives?: StreamResult[];
  resumeSourceOnError?: boolean;
  /**
   * Set for a Live TV channel. Its presence is what routes to the dedicated
   * live player instead of the film modal — VyseTV's split between
   * `LiveTvPlayerPage` and `PlayerPage`. It carries the channel list the
   * channel was opened from, so ↑/↓ and the panel walk that list.
   */
  iptv?: IptvPlayback;
}

/** Profile PIN gate: shown instead of switching when the target profile has a PIN. */
const ProfilePinGate: React.FC<{
  profile: UserProfile;
  onUnlocked: () => void;
  onCancel: () => void;
  /** Called after a successful unlock of a pre-PBKDF2 PIN, to upgrade the stored hash. */
  onLegacyUnlock?: (pin: string) => void;
}> = ({ profile, onUnlocked, onCancel, onLegacyUnlock }) => {
  const [pin, setPin] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const submit = async () => {
    if (busy) return;
    setBusy(true);
    try {
      if (!(await verifyPin(pin, profile.pinHash))) {
        setError('Wrong PIN.');
        setPin('');
        return;
      }
      // PINs set before PBKDF2 are still a bare SHA-256 digest, which a 4-digit
      // search breaks instantly. This is the one moment the plaintext is
      // available, so upgrade it now rather than leaving it weak forever.
      if (!isPbkdf2Hash(profile.pinHash)) onLegacyUnlock?.(pin);
      onUnlocked();
    } finally {
      setBusy(false);
    }
  };
  return (
    <div className="modal-backdrop" style={{ zIndex: 300 }} onMouseDown={(event) => event.target === event.currentTarget && onCancel()}>
      <section role="dialog" aria-modal="true" aria-label={`Enter PIN for ${profile.name}`} style={{ margin: 'auto', background: 'var(--surface)', border: '1px solid var(--line-strong)', borderRadius: '16px', padding: '26px 24px', width: 'min(320px, 90vw)', textAlign: 'center' }}>
        <h2 style={{ margin: '0 0 4px', fontSize: '17px', color: 'var(--text)' }}>Enter PIN for {profile.name}</h2>
        <p style={{ margin: '0 0 14px', fontSize: '12.5px', color: 'var(--muted)' }}>This profile is protected.</p>
        <input
          value={pin}
          onChange={(event) => { setPin(event.target.value.replace(/\D/g, '').slice(0, 8)); setError(''); }}
          onKeyDown={(event) => { if (event.key === 'Enter' && pin.length >= 4) void submit(); }}
          inputMode="numeric"
          autoFocus
          placeholder="••••"
          style={{ width: '100%', textAlign: 'center', letterSpacing: '0.5em', fontSize: '20px', padding: '10px 0', borderRadius: '10px', border: error ? '1px solid var(--danger)' : '1px solid var(--line-strong)', background: 'var(--bg)', color: 'var(--text)' }}
        />
        {error && <p style={{ margin: '8px 0 0', fontSize: '12px', color: 'var(--danger)' }}>{error}</p>}
        <div style={{ display: 'flex', gap: '8px', marginTop: '16px' }}>
          <button onClick={onCancel} style={{ flex: 1, padding: '9px 0', borderRadius: '9px', border: '1px solid var(--line-strong)', background: 'var(--surface-2)', color: 'var(--text)', fontSize: '13px', fontWeight: 600, cursor: 'pointer' }}>Cancel</button>
          {/* PBKDF2 at 210k iterations takes a visible moment, so the button
              reports that it is working instead of appearing to swallow the tap
              and inviting a second press on top of the first. */}
          <button onClick={() => void submit()} disabled={pin.length < 4 || busy} style={{ flex: 1, padding: '9px 0', borderRadius: '9px', border: 'none', background: pin.length >= 4 && !busy ? 'var(--danger)' : 'var(--surface-3)', color: '#fff', fontSize: '13px', fontWeight: 600, cursor: pin.length >= 4 && !busy ? 'pointer' : 'default' }}>{busy ? 'Checking…' : 'Unlock'}</button>
        </div>
      </section>
    </div>
  );
};


const App: React.FC = () => {
  const [view, setView] = useState<AppView>(() => parseHashView());
  const [query, setQuery] = useState('');
  // Universal search extras (music + books/comics) and cross-tab deep links.
  const [discoverExtras, setDiscoverExtras] = useState<{ music: MusicTrack[]; books: BookItem[] } | null>(null);
  const [searchPrefill, setSearchPrefill] = useState<{ view: AppView; term: string } | null>(null);
  const [pinGateProfile, setPinGateProfile] = useState<UserProfile | null>(null);
  const [personModal, setPersonModal] = useState<{ id: number; name: string } | null>(null);
  const [discoverFilters, setDiscoverFilters] = useState<DiscoverFilters>(DEFAULT_DISCOVER_FILTERS);
  const [discoverPage, setDiscoverPage] = useState(1);
  const [discoverHasMore, setDiscoverHasMore] = useState(false);
  const [discoverLoadingMore, setDiscoverLoadingMore] = useState(false);

  const [catalog, setCatalog] = useState<HomeCatalog>(() => { try { return readHomeCache(window.localStorage) || EMPTY_HOME_CATALOG; } catch { return EMPTY_HOME_CATALOG; } });
  const [catalogState, setCatalogState] = useState<LoadState>('idle');
  const [catalogError, setCatalogError] = useState('');
  const [jellyfinSnapshot, setJellyfinSnapshot] = useState<(JellyfinSnapshot & { profileId: string }) | null>(null);
  const [imdxSpotlight, setImdxSpotlight] = useState<MediaItem[]>([]);
  const [discoverItems, setDiscoverItems] = useState<MediaItem[]>([]);
  const [discoverLoading, setDiscoverLoading] = useState(false);
  const [discoverError, setDiscoverError] = useState('');

  // A cross-tab search prefill is one-shot. Once the user leaves the target tab
  // it must be cleared, otherwise returning later re-applies the stale term on
  // top of whatever they are typing.
  useEffect(() => {
    if (searchPrefill && view !== searchPrefill.view) setSearchPrefill(null);
  }, [view, searchPrefill]);

  const [selected, setSelected] = useState<MediaItem | null>(null);
  const [sourceState, setSourceState] = useState<SourceRequest | null>(null);
  const [embedState, setEmbedState] = useState<SourceRequest | null>(null);
  const [player, setPlayer] = useState<ActivePlayerState | null>(null);
  const playerIdentityRef = useRef<string | null>(null);
  const playerIdentity = player ? JSON.stringify([player.media.id, player.season, player.episode, player.stream.id]) : null;
  playerIdentityRef.current = playerIdentity;
  const [nextEpisodeLoading, setNextEpisodeLoading] = useState(false);
  const [toast, setToast] = useState<ToastMessage | null>(null);

  const playbackPositionRef = useRef(0);
  const lastBackExitPromptRef = useRef(0);
  const scrobbledKeysRef = useRef<Set<string>>(new Set());
  // Where playback started, so closing the player returns to the exact page
  // (and source list) instead of dumping the user somewhere else.
  const playbackOriginRef = useRef<{ view: AppView; source: SourceRequest | null; scrollY: number } | null>(null);
  const playerRef = useRef<ActivePlayerState | null>(null);
  playerRef.current = player;
  // Playback progress arrives ~4x/second from LibVLC. Persisting every tick
  // rewrote localStorage and re-rendered the whole app tree, which is what made
  // the UI stutter while a video was open. Keep the latest value in a ref and
  // flush it a few seconds apart (plus once on close).
  const latestProgressRef = useRef<{ currentTime: number; duration: number } | null>(null);
  const lastProgressFlushRef = useRef(0);
  const lastPlayerCloseRef = useRef(0);
  // Set for the duration of a close, so the duplicate press cannot re-run it.
  const closingRef = useRef(false);
  // The back handler runs from an event-listener closure, which can still hold
  // the state from before the player closed. Refs make it read the *current*
  // value, so a press right after closing cannot decide the source list is gone
  // and fall through to "navigate home".
  const sourceStateRef = useRef<SourceRequest | null>(null);
  sourceStateRef.current = sourceState;
  const embedStateRef = useRef<SourceRequest | null>(null);
  embedStateRef.current = embedState;
  const selectedRef = useRef<MediaItem | null>(null);
  selectedRef.current = selected;
  const viewRef = useRef<AppView>(view);
  viewRef.current = view;
  // `closePlayer` is declared before `upsertHistory`; this ref bridges the two
  // without making every memoised callback depend on it.
  const upsertHistoryRef = useRef<((patch: {
    media: MediaItem;
    stream?: StreamResult;
    season?: number;
    episode?: number;
    episodeTitle?: string;
    currentTime?: number;
    duration?: number;
  }) => void) | null>(null);
  // Bumped whenever a new Discover search starts. "Load more" captures the
  // token so a page fetched for an older query cannot be appended afterwards.
  const discoverRequestRef = useRef(0);

  const [addons, setAddons] = usePersistentState<InstalledAddon[]>('praha.v2.addons', [CINEMETA_ADDON]);
  const [repositories, setRepositories] = usePersistentState<NuvioRepository[]>('praha.v2.nuvio-repositories', []);
  // VyseTV's JavaScript plugin repositories: unlike a Nuvio repository, whose
  // scrapers ship inline, these carry a URL to a script that is fetched and run
  // on demand. Persisted the same way, and keyed separately so the two shelves
  // cannot overwrite each other.
  const [pluginRepositories, setPluginRepositories] = usePersistentState<PluginRepository[]>('praha.v2.plugin-repositories', []);

  // A plugin repository is also an addon: its plugins' catalogs are rows on Home
  // and results in Discover, and its titles' details are asked of the plugin that
  // listed them (VyseTV's `Addon.ofPlugins`). Handing the list to the bridge is
  // what lets a `pl:`-prefixed id be resolved back to its repository.
  useEffect(() => {
    pluginCatalogs.setInstalledPluginRepositories(pluginRepositories);
  }, [pluginRepositories]);

  const pluginAddons = useMemo(() => pluginCatalogs.pluginAddons(pluginRepositories), [pluginRepositories]);

  /**
   * Every addon the browsing and details pages use: the installed ones, then the
   * plugin repositories'. A real addon with the same URL wins — it is the same
   * repository read as an addon, and installing it twice would list its rows twice.
   */
  const allAddons = useMemo(() => {
    const installedUrls = new Set(addons.map((addon) => addon.manifestUrl));
    return [...addons, ...pluginAddons.filter((addon) => !installedUrls.has(addon.manifestUrl))];
  }, [addons, pluginAddons]);

  // Pre-installed addons: added once on startup if missing (existing installs
  // get them too). NoTorrent ships big series/movie catalogs out of the box.
  const PREINSTALLED_ADDONS = useMemo(() => [
    { url: 'https://addon.notorrent2.workers.dev/manifest.json', manifestId: 'com.notorrent.addon' },
  ], []);
  const preinstallRef = useRef(false);
  useEffect(() => {
    if (preinstallRef.current) return;
    preinstallRef.current = true;
    let alive = true;
    void (async () => {
      for (const preset of PREINSTALLED_ADDONS) {
        if (addons.some((addon) => addon.manifestUrl === preset.url || addon.manifest?.id === preset.manifestId)) continue;
        try {
          const installed = await fetchStremioManifest(preset.url);
          if (!alive) return;
          setAddons((existing) => (
            existing.some((addon) => addon.manifest?.id === installed.manifest?.id) ? existing : [...existing, installed]
          ));
          notify(`${installed.manifest?.name || 'Addon'} pre-installed.`);
        } catch {
          // Addon unreachable right now — the user can install it manually.
        }
      }
    })();
    return () => { alive = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const [nuvioSettings, setNuvioSettings] = usePersistentState<Record<string, Record<string, unknown>>>('praha.v2.nuvio-settings', {});
  const [rawSettings, setSettings] = usePersistentState<AppSettings>('praha.v2.settings', DEFAULT_SETTINGS);
  const settings = useMemo(() => normalizeSettings(rawSettings), [rawSettings]);

  useEffect(() => {
    void configureAppDns(settings.dnsProvider || 'system', settings.dnsFallback !== false);
  }, [settings.dnsProvider, settings.dnsFallback]);

  // Media3 reads night mode and buffer overrides when it builds a session, so
  // every settings change is pushed down before the next playback starts.
  useEffect(() => {
    void applyPlaybackTuning(settings.player);
  }, [settings.player]);

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', settings.accent || 'gold');
  }, [settings.accent]);

  const [profiles, setProfiles] = usePersistentState<UserProfile[]>('praha.v2.profiles', [DEFAULT_PROFILE]);
  const [activeProfileId, setActiveProfileId] = usePersistentState<string>('praha.v2.active-profile', DEFAULT_PROFILE.id);
  const [sessionProfilePicked, setSessionProfilePicked] = useState<boolean>(() => {
    if (typeof window === 'undefined') return true;
    try {
      return Boolean(window.sessionStorage.getItem(SESSION_PROFILE_KEY));
    } catch {
      return false;
    }
  });
  const [profileSwitcherOpen, setProfileSwitcherOpen] = useState(false);
  const [availableUpdate, setAvailableUpdate] = useState<UpdateInfo | null>(null);
  const profilePickerCompleted = sessionProfilePicked || settings.askProfileOnStartup === false;
  const showProfileGate = profileSwitcherOpen || !profilePickerCompleted;

  const activeProfile = useMemo(
    () => profiles.find((p) => p.id === activeProfileId) || profiles[0] || DEFAULT_PROFILE,
    [profiles, activeProfileId],
  );

  useEffect(() => { setJellyfinSnapshot(null); }, [activeProfile.id]);

  // Push the effective adult-content mode into the services. Kids profiles are
  // forced to 'off' inside the gate, so this is the single place that decides.
  useEffect(() => {
    setNsfwContext(settings, activeProfile);
  }, [settings.nsfw, activeProfile.isKids]);

  const watchlistKey = activeProfile.id === 'default'
    ? 'praha.v2.watchlist'
    : `praha.v2.profile.${activeProfile.id}.watchlist`;
  const historyKey = activeProfile.id === 'default'
    ? 'praha.v2.history'
    : `praha.v2.profile.${activeProfile.id}.history`;

  const [watchlist, setWatchlist] = usePersistentState<MediaItem[]>(watchlistKey, []);
  const [savedReading, setSavedReading] = usePersistentState<ReadingEntry[]>(`${watchlistKey}.reading`, []);
  const [readingTarget, setReadingTarget] = useState<ReadingEntry | null>(null);
  const toggleReading = (entry: ReadingEntry) => {
    const key = readingKey(entry);
    setSavedReading((current) => current.some((item) => readingKey(item) === key)
      ? current.filter((item) => readingKey(item) !== key)
      : [entry, ...current]);
  };
  const [history, setHistory] = usePersistentState<WatchProgress[]>(historyKey, []);
  const recentTitles = useMemo(() => {
    const latest = new Map<string, WatchProgress>();
    for (const entry of history) {
      if (!latest.has(entry.media.id)) latest.set(entry.media.id, entry);
    }
    return [...latest.values()].slice(0, 50);
  }, [history]);
  const lastSourceFor = (media: MediaItem) => {
    const stream = history.find((entry) => entry.media.id === media.id && entry.lastStream)?.lastStream;
    return stream ? sourceKey(stream) : '';
  };
  const [homeRowsRaw, setHomeRows] = usePersistentState<HomeRowSettings>(`praha.v2.profile.${activeProfile.id}.home-rows`, DEFAULT_HOME_ROWS);
  const homeRows = useMemo(() => normalizeHomeRows(homeRowsRaw), [homeRowsRaw]);
  const [preferredSource, setPreferredSource] = usePersistentState<string>(`praha.v2.profile.${activeProfile.id}.preferred-source`, '');

  // Spatial D-Pad / Android TV remote navigation (pauses automatically while video player is open)
  useSpatialNavigation(settings.dpadNavigation, Boolean(player));

  const tmdbReady = Boolean(settings.tmdbApiKey?.trim());
  const imdxEnabled = imdxService.isEnabled(settings.imdx);
  const imdxBaseUrl = settings.imdx.baseUrl;
  const imdxApiKey = settings.imdx.apiKey;

  const notify = useCallback((message: string, tone: 'default' | 'success' | 'error' = 'default') => {
    setToast({ id: Date.now(), message, tone });
  }, []);

  const saveReading = (entry: ReadingEntry) => {
    const key = readingKey(entry);
    setSavedReading((current) => current.some((saved) => readingKey(saved) === key) ? current : [entry, ...current]);
    notify(`${entry.item.title} saved to your library.`, 'success');
  };

  // Every profile switch (Settings dropdown, Navigation dropdown and the full
  // ProfilePicker) funnels through these helpers so a PIN-protected profile can
  // never be entered by bypassing the PIN gate.
  const pendingPinProfileRef = useRef<string | null>(null);

  const commitProfileSwitch = useCallback((profileId: string) => {
    const target = profiles.find((p) => p.id === profileId);
    setActiveProfileId(profileId);
    try {
      window.sessionStorage.setItem(SESSION_PROFILE_KEY, profileId);
      window.localStorage.setItem('praha.v2.profile-picker-completed', 'true');
    } catch { /* ignore */ }
    setSessionProfilePicked(true);
    setProfileSwitcherOpen(false);
    if (target && profileId !== activeProfile.id) notify(`Switched to ${target.name}.`, 'success');
  }, [profiles, activeProfile.id, notify, setActiveProfileId]);

  const requestProfileSwitch = useCallback((profileId: string) => {
    const target = profiles.find((p) => p.id === profileId);
    if (target?.pinHash) {
      pendingPinProfileRef.current = profileId;
      setPinGateProfile(target);
      return;
    }
    commitProfileSwitch(profileId);
  }, [profiles, commitProfileSwitch]);

  // Autonomous In-App Update check on launch
  useEffect(() => {
    const timer = window.setTimeout(() => {
      const activeVersion = getNativeAppVersion() || APP_VERSION;
      checkForUpdates(activeVersion)
        .then((info) => {
          if (info && info.hasUpdate) {
            setAvailableUpdate(info);
          }
        })
        .catch(() => {});
    }, 2800);
    return () => window.clearTimeout(timer);
  }, []);

  const manualCheckUpdates = useCallback(async () => {
    notify('Checking for updates…');
    try {
      const activeVersion = getNativeAppVersion() || APP_VERSION;
      const info = await checkForUpdates(activeVersion);
      if (info && info.hasUpdate) {
        setAvailableUpdate(info);
      } else {
        notify(`PRAHA STREAM is up to date (v${activeVersion}).`, 'success');
      }
    } catch {
      notify('Unable to check for updates right now.', 'error');
    }
  }, [notify]);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 4200);
    return () => window.clearTimeout(timer);
  }, [toast]);

  useEffect(() => {
    document.documentElement.dataset.accent = settings.accent;
    document.documentElement.classList.toggle('reduce-motion', settings.reduceMotion);
  }, [settings.accent, settings.reduceMotion]);

  // URL hash deep-link synchronization
  useEffect(() => {
    const targetHash = `#/${view}`;
    if (window.location.hash !== targetHash) {
      window.history.replaceState(null, '', targetHash);
    }
  }, [view]);

  useEffect(() => {
    const onHashChange = () => {
      const next = parseHashView();
      setView(next);
    };
    window.addEventListener('hashchange', onHashChange);
    return () => window.removeEventListener('hashchange', onHashChange);
  }, []);

  const flushPlaybackProgress = useCallback(() => {
    const active = playerRef.current;
    const pending = latestProgressRef.current;
    if (active && pending) upsertHistoryRef.current?.({ ...active, ...pending });
  }, []);

  const closePlayer = useCallback(() => {
    // The player exposes two close paths (its ✕ button and the Android back
    // button) and the app may already be handling the same press, so make this
    // idempotent with a flag rather than a time window: a window would also
    // swallow a genuine close right after a quick reopen, leaving the player
    // stuck on screen.
    if (closingRef.current) return;
    closingRef.current = true;
    lastPlayerCloseRef.current = Date.now();

    try {
      nativeVlcStop();
      document.documentElement.classList.remove('player-vlc-active');
      document.body.classList.remove('player-vlc-active');
      document.getElementById('root')?.classList.remove('player-vlc-active');
      document.exitFullscreen?.().catch(() => undefined);
    } catch {}

    flushPlaybackProgress();
    latestProgressRef.current = null;
    lastProgressFlushRef.current = 0;

    // Where playback started wins. With no recorded origin, the source list
    // that is still mounted underneath is the right place to land.
    const origin = playbackOriginRef.current;
    playbackOriginRef.current = null;
    setPlayer(null);
    if (!origin) return;
    setView(origin.view);
    setSourceState(origin.source);
    const y = origin.scrollY;
    window.requestAnimationFrame(() => window.scrollTo({ top: y, behavior: 'auto' }));
  }, [flushPlaybackProgress]);

  // Re-arm the close guard whenever a player is actually on screen again.
  useEffect(() => {
    if (player) closingRef.current = false;
  }, [player]);

  // Android Hardware Back Button handler
  useEffect(() => {
    const onHardwareBack = (event: Event) => {
      event.preventDefault?.();
      // The native back button and the player's own Escape/exit handler both
      // fire for a single press. Once the player is closing, a stray second
      // press must not fall through this chain and land the user on Home.
      if (!playerRef.current && Date.now() - lastPlayerCloseRef.current < 400) return;
      if (document.fullscreenElement) {
        document.exitFullscreen().catch(() => undefined);
        return;
      }
      if (pinGateProfile) {
        // Back must never dismiss the PIN prompt and fall through into the
        // underlying picker / exit, which would let a protected profile through.
        pendingPinProfileRef.current = null;
        setPinGateProfile(null);
        return;
      }
      if (profileSwitcherOpen) {
        setProfileSwitcherOpen(false);
        return;
      }
      if (playerRef.current) {
        closePlayer();
        return;
      }
      const musicBack = document.querySelector<HTMLButtonElement>('[data-music-back]');
      if (musicBack) { musicBack.click(); return; }
      if (embedStateRef.current) {
        setEmbedState(null);
        return;
      }
      if (sourceStateRef.current) {
        setSourceState(null);
        return;
      }
      if (selectedRef.current) {
        setSelected(null);
        return;
      }
      const pageClose = [...document.querySelectorAll<HTMLButtonElement>('[data-android-back]')].reverse()
        .find((button) => button.getClientRects().length > 0);
      if (pageClose) { pageClose.click(); return; }
      if (viewRef.current !== 'home') {
        setView('home');
        return;
      }
      const now = Date.now();
      if (now - lastBackExitPromptRef.current < 2200) {
        exitAndroidApp();
      } else {
        lastBackExitPromptRef.current = now;
        notify('Press back again to exit PRAHA STREAM.');
      }
    };

    window.addEventListener('praha:hardware-back', onHardwareBack);
    return () => window.removeEventListener('praha:hardware-back', onHardwareBack);
    // Everything the handler reads *after* the PIN gate goes through refs, so it
    // stays correct without re-subscribing. These four are the exception: they
    // are read as plain state at the top of the chain and would otherwise be
    // captured from the first render. Re-subscribing when they change is
    // harmless — the listener is a single function swap, not a re-render — so
    // the dependency list is accurate rather than aspirational.
  }, [pinGateProfile, profileSwitcherOpen, notify, closePlayer]);

  // Warm the player chunk while the user browses. It is ~800KB of player code
  // plus mpv/hls glue, and fetching it on the first tap left a visible freeze
  // between "Play" and the video appearing. Loading it during idle keeps the
  // tap instant without blocking first paint.
  useEffect(() => {
    let cancelled = false;
    const warm = () => {
      if (cancelled) return;
      void import('./components/PlayerModal').catch(() => undefined);
    };
    const idle = (window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number }).requestIdleCallback;
    if (typeof idle === 'function') {
      const handle = idle(warm, { timeout: 4000 });
      return () => {
        cancelled = true;
        (window as Window & { cancelIdleCallback?: (id: number) => void }).cancelIdleCallback?.(handle);
      };
    }
    const timer = window.setTimeout(warm, 1800);
    return () => { cancelled = true; window.clearTimeout(timer); };
  }, []);

  // Custom background image (port of PlayTorrio's custom background): URL
  // based, dimmed with a scrim so text stays readable.
  useEffect(() => {
    const url = (settings.customBackground || '').trim();
    if (url && /^https?:\/\//.test(url)) {
      // The URL is interpolated into a CSS `url("…")` token inside a style
      // string, so a quote or a closing paren in it ends the token early and the
      // rest is parsed as CSS. Only `"` used to be stripped. Escaping the CSS
      // metacharacters (and stripping the newlines that would break the
      // declaration outright) keeps the whole value inside the url() token.
      const safe = url.replace(/["'()\\\r\n]/g, '');
      document.body.style.backgroundImage = `linear-gradient(rgba(8,9,11,.82), rgba(8,9,11,.9)), url("${safe}")`;
      document.body.style.backgroundSize = 'cover';
      document.body.style.backgroundPosition = 'center';
      document.body.style.backgroundAttachment = 'fixed';
    } else {
      document.body.style.backgroundImage = '';
    }
    return () => { document.body.style.backgroundImage = ''; };
  }, [settings.customBackground]);

  const updatePlayerSettings = useCallback((patch: Partial<PlayerSettings>) => {
    setSettings((current) => {
      const norm = normalizeSettings(current);
      return { ...norm, player: { ...norm.player, ...patch } };
    });
  }, [setSettings]);

  const loadCatalog = useCallback(() => {
    if (!tmdbReady) {
      setCatalog(EMPTY_HOME_CATALOG);
      setCatalogState('idle');
      setCatalogError('');
      // Without a TMDB key the optional IMDx provider can still supply a catalog.
      if (imdxEnabled) {
        let active = true;
        setCatalogState('loading');
        Promise.all([
          imdxService.list(settings.imdx, ['MOVIE']).catch(() => [] as MediaItem[]),
          imdxService.list(settings.imdx, ['TV_SERIES']).catch(() => [] as MediaItem[]),
        ]).then(([movies, series]) => {
          if (!active) return;
          if (!movies.length && !series.length) {
            setCatalogError('IMDx returned no titles. Check the IMDx card in Settings, or add a TMDB key.');
            setCatalogState('error');
            return;
          }
          setCatalog({
            hero: uniqueMedia([...series, ...movies]).filter((item) => item.poster).slice(0, 5),
            trending: uniqueMedia([...series, ...movies]).slice(0, 20),
            movies: uniqueMedia(movies).slice(0, 20),
            series: uniqueMedia(series).slice(0, 20),
            topRated: uniqueMedia([...movies, ...series])
              .filter((item) => (item.rating || 0) >= 7)
              .sort((a, b) => (b.rating || 0) - (a.rating || 0))
              .slice(0, 20),
          });
          setCatalogState('ready');
        }).catch((error) => {
          if (!active) return;
          setCatalogError(error instanceof Error ? error.message : 'IMDx could not be reached.');
          setCatalogState('error');
        });
        return () => { active = false; };
      }
      return;
    }
    let active = true;
    setCatalogState('loading');
    setCatalogError('');
    (async () => {
      // Each row can render as soon as it arrives; a slow endpoint must not
      // hold the entire home screen hostage.
      const rows = [
        ['trending', () => tmdbService.trending('all', 'week')],
        ['movies', () => tmdbService.catalog('popular', 'movie')],
        ['series', () => tmdbService.catalog('popular', 'tv')],
        ['topRated', () => tmdbService.catalog('top_rated', 'movie')],
      ] as const;
      let successes = 0;
      let lastError: unknown;
      await Promise.all(rows.map(async ([name, fetchRow]) => {
        try {
          const items = uniqueMedia(await fetchRow());
          if (!active) return;
          successes++;
          setCatalog((current) => {
            const next = { ...current, [name]: items };
            if (name === 'trending' || name === 'movies') {
              next.hero = uniqueMedia([...next.trending, ...next.movies]).filter((item) => item.backdrop).slice(0, 5);
            }
            writeHomeCache(window.localStorage, next);
            return next;
          });
          setCatalogState('ready');
        } catch (error) { lastError = error; }
      }));
      if (active && !successes) {
        setCatalogError(lastError instanceof Error ? lastError.message : 'TMDB could not be reached.');
        setCatalogState('error');
      }
    })();
    return () => { active = false; };
  }, [tmdbReady, imdxEnabled, imdxBaseUrl, imdxApiKey]);

  useEffect(() => {
    if (!profilePickerCompleted) return;
    return loadCatalog();
  }, [loadCatalog, profilePickerCompleted]);

  // Optional IMDx (Tiffara) spotlight row. Runs alongside TMDB — it never replaces it.
  useEffect(() => {
    if (!profilePickerCompleted || !imdxEnabled) {
      setImdxSpotlight([]);
      return;
    }
    let active = true;
    Promise.all([
      imdxService.list(settings.imdx, ['MOVIE']).catch(() => [] as MediaItem[]),
      imdxService.list(settings.imdx, ['TV_SERIES']).catch(() => [] as MediaItem[]),
    ]).then(([movies, series]) => {
      if (active) setImdxSpotlight(uniqueMedia([...movies, ...series]).slice(0, 20));
    }).catch(() => undefined);
    return () => { active = false; };
  }, [profilePickerCompleted, imdxEnabled, imdxBaseUrl, imdxApiKey]);

  // Discover search & filtered TMDB /discover + Stremio catalogs
  useEffect(() => {
    if (!profilePickerCompleted || view !== 'discover') return;
    let active = true;
    // Any new search invalidates pages requested by an earlier "Load more".
    // Clear the pagination flag here too: the invalidated request's `finally`
    // deliberately skips its own reset (isCurrent() is false), so without this
    // `discoverLoadingMore` would stay true and block every future page load.
    discoverRequestRef.current += 1;
    setDiscoverLoadingMore(false);
    const timer = window.setTimeout(async () => {
      setDiscoverLoading(true);
      setDiscoverError('');
      setDiscoverPage(1);
      const term = query.trim();
      if (term) noteSearchTerm(term);
      try {
        if (term) {
          const imdxOn = imdxEnabled;
          const folkComics = ARCHIVE_COLLECTIONS.find((c) => c.id === 'folk-comics') || ARCHIVE_COLLECTIONS[0];
          const [tmdb, stremio, anime, imdx, musicTracks, bookHits] = await Promise.all([
            tmdbReady ? tmdbService.search(term, 1).catch(() => []) : Promise.resolve([]),
            searchStremioAddons(allAddons, term).catch(() => []),
            animeService.search(term, 1, 20).then((result) => result.items).catch(() => []),
            imdxOn ? imdxService.search(term, settings.imdx).catch(() => []) : Promise.resolve([]),
            // Universal search: also sweep the non-video tabs so one query
            // covers the whole app.
            OctaveMusicService.searchFull(term)
              .then((data) => data.tracks.slice(0, 6))
              .catch(() => [] as MusicTrack[]),
            BooksService.searchArchive(term, folkComics, 1, 8).catch(() => [] as BookItem[]),
          ]);
          if (active) {
            setDiscoverItems(uniqueMedia([...tmdb, ...imdx, ...anime, ...stremio]));
            // Only sources the active filter still shows may keep "Load more"
            // alive; otherwise the button pages in results the filter hides.
            const source = discoverFilters.source;
            setDiscoverHasMore(
              ((source === 'all' || source === 'tmdb') && tmdb.length >= 16)
              || ((source === 'all' || source === 'imdx') && imdx.length >= 12)
              || ((source === 'all' || source === 'stremio') && anime.length >= 20),
            );
            setDiscoverExtras({ music: musicTracks, books: bookHits });
          }
        } else if (discoverFilters.source === 'imdx' && imdxService.isEnabled(settings.imdx)) {
          const [movies, series] = await Promise.all([
            imdxService.list(settings.imdx, ['MOVIE']).catch(() => []),
            imdxService.list(settings.imdx, ['TV_SERIES']).catch(() => []),
          ]);
          if (active) {
            setDiscoverItems(uniqueMedia([...movies, ...series]));
            setDiscoverHasMore(false);
            setDiscoverExtras(null);
          }
        } else {
          const addonGenre = discoverFilters.genre !== 'all' ? discoverFilters.genre : undefined;
          const catalogJobs = discoverFilters.source !== 'tmdb'
            ? allAddons.filter((addon) => addon.enabled).flatMap((addon) => {
                // A plugin repository numbers its catalogs `<plugin>/<catalog>`,
                // so it has no `top` to pick: its own first lists are browsed
                // instead (VyseTV shows them all; two keeps Discover readable).
                const catalogs = addon.plugins
                  ? addon.manifest.catalogs
                      .filter((cat) => ['movie', 'series'].includes(cat.type) && !cat.extra?.some((extra) => extra.isRequired))
                      .slice(0, 2)
                  : addon.manifest.catalogs.filter((cat) => cat.id === 'top').slice(0, 2);
                return catalogs.map((cat) => fetchStremioCatalog(addon, cat, { genre: addonGenre }).catch(() => []));
              })
            : [];
          const [addonItems, tmdbDiscovered] = await Promise.all([
            Promise.all(catalogJobs),
            tmdbReady && discoverFilters.source !== 'stremio'
              ? tmdbService.discover(discoverFilters, 1)
              : Promise.resolve({ items: [], hasMore: false }),
          ]);
          if (active) {
            setDiscoverItems(uniqueMedia([...tmdbDiscovered.items, ...addonItems.flat()]));
            setDiscoverHasMore(tmdbDiscovered.hasMore);
            setDiscoverExtras(null);
          }
        }
      } catch (error) {
        if (active) setDiscoverError(error instanceof Error ? error.message : 'Search failed.');
      } finally {
        if (active) setDiscoverLoading(false);
      }
    }, query ? 380 : 0);
    return () => { active = false; window.clearTimeout(timer); };
  }, [profilePickerCompleted, view, query, discoverFilters, allAddons, tmdbReady, imdxEnabled, imdxBaseUrl, imdxApiKey]);

  const loadMoreDiscover = useCallback(async () => {
    if (discoverLoadingMore || !discoverHasMore) return;
    const requestId = discoverRequestRef.current;
    const isCurrent = () => requestId === discoverRequestRef.current;
    const nextPage = discoverPage + 1;
    setDiscoverLoadingMore(true);
    try {
      const term = query.trim();
      if (term) {
        // Page only the sources the active filter displays.
        const source = discoverFilters.source;
        const [tmdb, anime] = await Promise.all([
          tmdbReady && (source === 'all' || source === 'tmdb')
            ? tmdbService.search(term, nextPage).catch(() => [])
            : Promise.resolve([]),
          source === 'all' || source === 'stremio'
            ? animeService.search(term, nextPage, 20).then((result) => result.items).catch(() => [])
            : Promise.resolve([]),
        ]);
        if (!isCurrent()) return;
        setDiscoverItems((prev) => uniqueMedia([...prev, ...tmdb, ...anime]));
        setDiscoverPage(nextPage);
        setDiscoverHasMore(
          ((source === 'all' || source === 'tmdb') && tmdb.length >= 16)
          || ((source === 'all' || source === 'stremio') && anime.length >= 20),
        );
      } else {
        const more = await tmdbService.discover(discoverFilters, nextPage);
        if (!isCurrent()) return;
        setDiscoverItems((prev) => uniqueMedia([...prev, ...more.items]));
        setDiscoverPage(nextPage);
        setDiscoverHasMore(more.hasMore);
      }
    } catch {
      if (isCurrent()) setDiscoverHasMore(false);
    } finally {
      if (isCurrent()) setDiscoverLoadingMore(false);
    }
  }, [tmdbReady, discoverLoadingMore, discoverHasMore, discoverPage, query, discoverFilters]);

  const activeSourceCount = useMemo(() =>
    allAddons.filter((addon) => addon.enabled).length +
    repositories.filter((repo) => repo.enabled).length,
  [allAddons, repositories]);

  const navigate = (next: AppView) => {
    // The source list now stays mounted underneath the player (so closing the
    // player returns instantly), so a tab change must dismiss it explicitly —
    // otherwise its overlay would sit on top of the newly selected page.
    setSourceState(null);
    setEmbedState(null);
    setReadingTarget(null);
    setView(next);
    // Smooth scrolling across a page swap animates against content that is
    // being replaced, which stalls the Android WebView instead of gliding.
    window.scrollTo({ top: 0, behavior: settings.reduceMotion || isAndroidApp() ? 'auto' : 'smooth' });
  };

  const toggleWatchlist = (item: MediaItem, defaultStatus: LibraryStatus = 'plan') => {
    const exists = watchlist.some((entry) => entry.id === item.id);
    setWatchlist((current) =>
      exists
        ? current.filter((entry) => entry.id !== item.id)
        : [{ ...item, libraryStatus: item.libraryStatus || defaultStatus }, ...current],
    );
    if (mdblistConfigured(settings)) {
      void syncMdblistWatchlist(settings.mdblist.apiKey, item, !exists);
    }
    notify(exists ? `${item.title} removed from your library.` : `${item.title} saved to your library.`, 'success');
  };

  const updateWatchlistStatus = (item: MediaItem, status: LibraryStatus) => {
    setWatchlist((current) => {
      const exists = current.some((entry) => entry.id === item.id);
      if (exists) {
        return current.map((entry) => (entry.id === item.id ? { ...entry, libraryStatus: status } : entry));
      }
      return [{ ...item, libraryStatus: status }, ...current];
    });
    const exists = watchlist.some((entry) => entry.id === item.id);
    if (!exists && mdblistConfigured(settings)) {
      void syncMdblistWatchlist(settings.mdblist.apiKey, item, true);
    }
    notify(`${item.title} moved to ${status}.`, 'success');
  };

  const openDetails = (item: MediaItem) => {
    setSelected(item);
    const applyEnrichment = (enriched: MediaItem | null) => {
      if (enriched) setSelected((current) => (current?.id === item.id ? enriched : current));
    };
    const enrichWithImdx = (fallback?: MediaItem) => {
      if (!imdxService.isEnabled(settings.imdx)) return;
      imdxService.enrich(fallback || item, settings.imdx).then(applyEnrichment).catch(() => undefined);
    };

    if (item.source === 'anicore' || item.anime?.slug) {
      animeService.enrich(item)
        .then((enriched) => {
          applyEnrichment(enriched);
          if (!enriched.overview || !enriched.cast?.length) enrichWithImdx(enriched);
        })
        .catch(() => undefined);
      return;
    }
    if (item.source === 'imdx') {
      enrichWithImdx();
      return;
    }
    if (item.source === 'stremio') {
      // A metadata addon's own details come first (the one that listed the
      // title, then any other installed one); TMDB is the fallback inside
      // `meta()`, and the catalog's stub is the floor, so the page always
      // opens. The addon's episode list travels with the item because its ids
      // are what the stream addons must be asked by.
      metaAddons.meta(item, allAddons)
        .then((details) => {
          const enriched: MediaItem = {
            ...details.media,
            addonVideos: details.videos.length ? details.videos : undefined,
            // A collection's films are shown on its page and played on their own,
            // so the item keeps them by their own name rather than folding them
            // into `recommendations` — the source list has to know it is a
            // collection and which film to start with.
            addonParts: details.parts.length ? details.parts : undefined,
            recommendations: details.parts.length ? details.parts : details.media.recommendations,
          };
          applyEnrichment(enriched);
          if (tmdbReady && !enriched.cast?.length && (enriched.tmdbId || enriched.imdbId)) {
            tmdbService.enrich(enriched, settings.tmdbEnrichment).then(applyEnrichment).catch(() => undefined);
          }
        })
        .catch(() => undefined);
      return;
    }
    if (tmdbReady && (item.tmdbId || item.imdbId || item.id.startsWith('tt'))) {
      tmdbService.enrich(item, settings.tmdbEnrichment)
        .then((enriched) => {
          applyEnrichment(enriched);
          if (!enriched.cast?.length && !enriched.trailerKey) enrichWithImdx(enriched);
        })
        .catch(() => enrichWithImdx());
      return;
    }
    enrichWithImdx();
  };

  const openEmbeddedPlayers = (media: MediaItem, season?: number, episode?: number) => {
    const existing = history.find((entry) => entry.media.id === media.id);
    setSelected(null);
    setEmbedState({ media, season: season ?? existing?.season ?? 1, episode: episode ?? existing?.episode ?? 1 });
  };

  /**
   * A CloudStream extension returns its own item data, not a TMDB title, so the
   * details page is built from what the extension reported and the extension
   * itself supplies the sources. There is nothing for TMDB to enrich here — the
   * item may not even exist in TMDB — so this goes straight to the source list.
   */
  const openCloudStreamItem = async (item: CloudStreamSearchItem, save = false) => {
    try {
      const response = await loadTitle(item.apiName, item.url);
      const isSeries = response.kind === 'series' || response.kind === 'anime';
      const media: MediaItem = {
        id: `cloudstream:${item.apiName}:${item.url}`,
        type: isSeries ? 'series' : 'movie',
        title: response.name || item.name,
        overview: response.plot || '',
        poster: response.posterUrl || item.posterUrl || '',
        backdrop: response.backgroundPosterUrl || undefined,
        logo: response.logoUrl || undefined,
        year: response.year ? String(response.year) : undefined,
        rating: response.score ?? undefined,
        genres: response.tags ?? [],
        source: 'cloudstream',
        cloudstreamApiName: item.apiName,
        cloudstreamUrl: item.url,
        cloudstreamPlayables: response.playables,
      };
      if (save) {
        setWatchlist((current) => current.some((saved) => saved.id === media.id)
          ? current
          : [{ ...media, libraryStatus: 'plan' }, ...current]);
        notify(`${media.title} saved to your library.`, 'success');
      } else if (isSeries) {
        // Each playable is one episode; the season/episode numbers the extension
        // reported are what SourceModal matches against.
        const first = response.playables[0];
        openSources(media, first?.season ?? 1, first?.episode ?? 1);
      } else {
        openSources(media);
      }
    } catch (err) {
      notify(err instanceof Error ? err.message : save ? 'That title could not be saved.' : 'That title could not be opened.', 'error');
    }
  };

  /**
   * Extensions can open a title themselves (their own "next episode" or related
   * links). The native host forwards that as a `details` event; without a
   * subscriber it was dropped and the button looked dead. The ref keeps the
   * subscription stable while still calling the latest openCloudStreamItem.
   */
  const openCloudStreamItemRef = useRef(openCloudStreamItem);
  openCloudStreamItemRef.current = openCloudStreamItem;
  useEffect(() => onDetailsRequested(({ apiName, url, name }) => {
    void openCloudStreamItemRef.current({ apiName, url, name });
  }), []);

  const openSources = (item: MediaItem, season?: number, episode?: number, episodeTitle?: string, retryStream?: StreamResult) => {
    // A collection from a metadata addon (TMDB Collections and the like) has no
    // films of its own to play: its first film not watched to the end plays, as
    // the film it is. Same rule as VyseTV's player page.
    if (item.addonParts?.length && episode == null) {
      const part = item.addonParts.find((film) => {
        const seen = history.find((entry) => entry.media.id === film.id);
        return !seen || seen.progress < 85;
      }) ?? item.addonParts[0];
      openSources(part, undefined, undefined, part.title);
      return;
    }
    const existing = history.find((h) => h.media.id === item.id);
    setSelected(null);
    const request = {
      media: item,
      season: season ?? existing?.season ?? (item.type === 'series' ? 1 : undefined),
      episode: episode ?? existing?.episode ?? (item.type === 'series' ? 1 : undefined),
    };
    setSourceState({
      ...request,
      retryStream,
      episodeTitle: episodeTitle ?? history.find((entry) => matchesPlayback(entry, request))?.episodeTitle,
    });
  };

  const upsertHistory = useCallback((patch: {
    media: MediaItem;
    stream?: StreamResult;
    season?: number;
    episode?: number;
    episodeTitle?: string;
    currentTime?: number;
    duration?: number;
  }) => {
    setHistory((current) => {
      const prev = current.find((entry) => matchesPlayback(entry, patch));
      const duration = patch.duration ?? prev?.duration;
      const currentTime = patch.currentTime ?? prev?.currentTime ?? 0;
      // Placeholder-clip guard (port of Nuvio's WatchingPolicies): debrid and
      // scrape sources sometimes resolve to tiny sample/placeholder files —
      // never record meaningful progress for sub-2-minute "durations".
      const isPlaceholderClip = Boolean(duration && duration < 121);
      const progress = duration && duration > 0 && typeof currentTime === 'number' && !isPlaceholderClip
        ? Math.max(1, Math.min(100, Math.round((currentTime / duration) * 100)))
        : (prev?.progress || 1);

      const nextEntry: WatchProgress = {
        media: patch.media,
        progress,
        currentTime,
        duration,
        watchedAt: Date.now(),
        season: patch.season ?? prev?.season,
        episode: patch.episode ?? prev?.episode,
        episodeTitle: patch.episodeTitle ?? prev?.episodeTitle,
        lastStream: patch.stream ?? prev?.lastStream,
      };

      const scrobbleKey = `${patch.media.id}:${nextEntry.season || 0}:${nextEntry.episode || 0}`;
      if (progress >= 80 && !scrobbledKeysRef.current.has(scrobbleKey)) {
        scrobbledKeysRef.current.add(scrobbleKey);
        queueMicrotask(() => {
          scrobbleWatchProgress(nextEntry, settings.sync).catch(() => undefined);
        });
      }

      return [nextEntry, ...current.filter((entry) => !matchesPlayback(entry, patch))];
    });
  }, [setHistory, settings.sync]);

  upsertHistoryRef.current = upsertHistory;

  const removeHistoryEntry = useCallback((target: WatchProgress) => {
    setHistory((current) => current.filter((entry) => entry.media.id !== target.media.id));
    notify(`Removed ${target.media.title} from Continue Watching.`);
  }, [setHistory, notify]);

  // Remember the page + scroll offset the user pressed play from so closing the
  // player restores it (instead of landing on Home or the wrong tab).
  const rememberPlaybackOrigin = useCallback((keepSource: SourceRequest | null) => {
    playbackOriginRef.current = { view, source: keepSource, scrollY: window.scrollY || 0 };
  }, [view]);

  const startVideo = useCallback((next: ActivePlayerState, resumeLimit = 95) => {
    if (next.stream.sourceType === 'hikari' && next.stream.externalUrl) {
      void prahaRpc('openBrowser', [next.stream.externalUrl]).catch(() => notify('Could not open this external stream.', 'error'));
      return;
    }
    const existing = history.find((entry) => matchesPlayback(entry, next));
    const initialTime = existing && existing.progress < resumeLimit ? existing.currentTime || 0 : 0;
    upsertHistory(next);
    playbackPositionRef.current = initialTime;
    latestProgressRef.current = null;
    lastProgressFlushRef.current = 0;
    setPlayer({ ...next, initialTime });
  }, [history, upsertHistory, notify]);

  const resumeWatchEntry = (entry: WatchProgress) => {
    if (entry.lastStream && entry.progress < 96) {
      rememberPlaybackOrigin(null);
      startVideo({
        media: entry.media,
        stream: entry.lastStream,
        season: entry.season,
        episode: entry.episode,
        episodeTitle: entry.episodeTitle,
        resumeSourceOnError: true,
      }, 96);
      return;
    }
    openSources(entry.media, entry.season, entry.episode, entry.episodeTitle);
  };

  const playStream = (stream: StreamResult, season?: number, episode?: number, episodeTitle?: string, alternatives: StreamResult[] = []) => {
    if (!sourceState) return;
    // Keep the source list mounted so closing the player restores its results.
    rememberPlaybackOrigin(sourceState);
    startVideo({ media: sourceState.media, stream, season, episode, episodeTitle, alternatives });
  };

  const playStreamFromEmbed = (
    stream: StreamResult,
    season?: number,
    episode?: number,
    episodeTitle?: string,
    alternatives: StreamResult[] = [],
  ) => {
    const media = embedStateRef.current?.media;
    if (!media) return;
    rememberPlaybackOrigin(null);
    startVideo({ media, stream, season, episode, episodeTitle, alternatives });
  };

  const playExplorerStream = (media: MediaItem, stream: StreamResult) => {
    rememberPlaybackOrigin(null);
    startVideo({ media, stream });
  };

  const zapIptvChannel = useCallback((direction: 1 | -1) => {
    const channel = IptvZapStore.neighbor(direction);
    if (!channel) return;
    // The bar steps the persisted list, which carries no guide loader or
    // favourites key (neither survives JSON). Rebuild the whole list from the
    // store so zapping stays a list operation, the way the live player does it,
    // and hand the new channel over at its own place in it.
    const zap = IptvZapStore.get();
    const items = (zap?.channels ?? [channel]).map((entry) => ({ ...entry }));
    const index = Math.max(0, items.findIndex((entry) => entry.url === channel.url));
    const playback = buildIptvPlayback(channel, { items, index });
    if (!playbackOriginRef.current) {
      playbackOriginRef.current = { view, source: null, scrollY: window.scrollY || 0 };
    }
    latestProgressRef.current = null;
    lastProgressFlushRef.current = 0;
    setPlayer({ media: playback.media, stream: playback.stream, initialTime: 0, iptv: playback });
  }, [view]);

  const handlePlayerProgress = useCallback((currentTime: number, duration: number) => {
    if (!player || closingRef.current || playerIdentityRef.current !== playerIdentity) return;
    if (!Number.isFinite(currentTime) || currentTime < 0 || !Number.isFinite(duration) || duration <= 0) return;
    // The native engine can report zero before applying its initial seek.
    if (currentTime === 0 && !latestProgressRef.current && (player.initialTime ?? 0) > 1) return;
    playbackPositionRef.current = currentTime;
    latestProgressRef.current = { currentTime, duration };
    // Coalesce the ~4 Hz native tick into one write every 5s. The ref keeps the
    // newest value so nothing is lost when the player closes or the tab hides.
    const now = Date.now();
    if (now - lastProgressFlushRef.current < 5000) return;
    lastProgressFlushRef.current = now;
    upsertHistory({
      media: player.media,
      stream: player.stream,
      season: player.season,
      episode: player.episode,
      episodeTitle: player.episodeTitle,
      currentTime,
      duration,
    });
  }, [player, playerIdentity, upsertHistory]);

  // Flush the pending position when the app is backgrounded (Android home /
  // recents) — the player may never get a chance to emit another tick.
  useEffect(() => {
    const onHide = () => { if (document.visibilityState === 'hidden') flushPlaybackProgress(); };
    document.addEventListener('visibilitychange', onHide);
    window.addEventListener('pagehide', flushPlaybackProgress);
    return () => {
      document.removeEventListener('visibilitychange', onHide);
      window.removeEventListener('pagehide', flushPlaybackProgress);
    };
  }, [flushPlaybackProgress]);

  // Next-episode preload cache (port of Nuvio's PlayerNextEpisodeAutoPlay):
  // sources for the next episode are fetched before the card is tapped so the
  // switch is instant.
  const nextEpisodePreloadRef = useRef<{
    key: string;
    nextSeason: number;
    nextEp: number;
    nextTitle?: string;
    streams: StreamResult[];
  } | null>(null);

  const prepareNextEpisode = useCallback(async () => {
    if (!player || player.media.type !== 'series' || !player.season || !player.episode) return null;
    const key = `${player.media.id}:${player.season}:${player.episode}`;
    let nextSeason = player.season;
    let nextEp = player.episode + 1;
    let nextTitle: string | undefined;

    const animeSlug = player.media.anime?.slug
      || (player.media.source === 'anicore' ? player.media.id.slice('anicore:'.length) : '');

    if (tmdbReady && player.media.tmdbId) {
      const seasonEps = await tmdbService.getSeason(player.media.tmdbId, player.season).catch(() => []);
      if (seasonEps.length && nextEp > seasonEps.length) {
        nextSeason = player.season + 1;
        nextEp = 1;
      }
      const targetList = nextSeason === player.season
        ? seasonEps
        : await tmdbService.getSeason(player.media.tmdbId, nextSeason).catch(() => []);
      nextTitle = targetList.find((e) => e.episode === nextEp)?.title;
    } else if (animeSlug) {
      const animeEpisodes = await animeService.getEpisodes(animeSlug).catch(() => []);
      const seasonEps = animeEpisodes.filter((entry) => entry.season === player.season);
      if (seasonEps.length && nextEp > seasonEps.length) {
        nextSeason = player.season + 1;
        nextEp = 1;
      }
      const targetList = nextSeason === player.season
        ? seasonEps
        : animeEpisodes.filter((entry) => entry.season === nextSeason);
      nextTitle = targetList.find((e) => e.episode === nextEp)?.title;
    }

    const ids = await tmdbService.resolveIds(player.media).catch(() => ({
      tmdbId: player.media.tmdbId ? String(player.media.tmdbId) : undefined,
      imdbId: player.media.imdbId,
    }));
    const resolved = { ...player.media, imdbId: ids.imdbId || player.media.imdbId };
    const [stremio, nuvio] = await Promise.all([
      findStremioStreams(addons, resolved, nextSeason, nextEp),
      ids.tmdbId
        ? findNuvioStreams(repositories, ids.tmdbId, 'series', nextSeason, nextEp, nuvioSettings)
        : Promise.resolve({ streams: [], errors: [] }),
    ]);
    return { key, nextSeason, nextEp, nextTitle, streams: [...stremio.streams, ...nuvio.streams] };
  }, [player, tmdbReady, addons, repositories, nuvioSettings]);

  const preloadNextEpisode = useCallback(() => {
    if (!player || player.media.type !== 'series') return;
    const key = `${player.media.id}:${player.season || 0}:${player.episode || 0}`;
    if (nextEpisodePreloadRef.current?.key === key) return;
    void prepareNextEpisode().then((payload) => {
      if (payload && payload.streams.length) nextEpisodePreloadRef.current = payload;
    }).catch(() => undefined);
  }, [player, prepareNextEpisode]);

  const handleNextEpisode = async () => {
    if (!player || player.media.type !== 'series' || !player.season || !player.episode) return;
    setNextEpisodeLoading(true);
    try {
      const preloadKey = `${player.media.id}:${player.season}:${player.episode}`;
      const preloaded = nextEpisodePreloadRef.current;
      const next = preloaded?.key === preloadKey ? preloaded : await prepareNextEpisode();
      if (!next || playerRef.current !== player || closingRef.current) return;
      const { nextSeason: season, nextEp: episode, nextTitle: episodeTitle, streams } = next;
      const lastSource = sourceKey(player.stream);
      const preferred = streams.find((stream) => sourceKey(stream) === lastSource && !stream.url.startsWith('magnet:'))
        ?? streams.find((stream) => sourceKey(stream) === lastSource)
        ?? streams.find((stream) => !stream.url.startsWith('magnet:'))
        ?? streams[0];

      nextEpisodePreloadRef.current = null;
      if (preferred) {
        flushPlaybackProgress();
        startVideo({ media: player.media, stream: preferred, season, episode, episodeTitle, alternatives: streams.filter((stream) => stream !== preferred) });
        notify(`Playing S${season} E${episode}${episodeTitle ? ` — ${episodeTitle}` : ''}`, 'success');
      } else {
        closePlayer();
        openSources(player.media, season, episode, episodeTitle);
      }
    } catch {
      notify('Could not automatically load next episode.', 'error');
    } finally {
      setNextEpisodeLoading(false);
    }
  };

  // Profile management
  const createProfile = (
    name: string,
    avatarColor: string,
    isKids: boolean,
    avatarIcon?: ProfileAvatarIcon,
    avatarImage?: string,
  ) => {
    const id = `prof-${Date.now().toString(36)}`;
    const cleanImg = avatarImage?.trim() || undefined;
    const created: UserProfile = { id, name, avatarColor, avatarIcon, avatarImage: cleanImg, isKids, createdAt: Date.now() };
    setProfiles((cur) => [...cur, created]);
    if (!showProfileGate) {
      setActiveProfileId(id);
      notify(`Switched to ${name}.`, 'success');
    } else {
      notify(`Added profile ${name}.`, 'success');
    }
    return created;
  };

  const updateProfile = (
    profileId: string,
    patch: Partial<Pick<UserProfile, 'name' | 'avatarColor' | 'isKids' | 'avatarIcon' | 'avatarImage' | 'pinHash'>>,
  ) => {
    setProfiles((cur) => cur.map((prof) => (prof.id === profileId ? { ...prof, ...patch } : prof)));
    notify('Profile updated.', 'success');
  };

  const deleteProfile = (profileId: string) => {
    if (profileId === 'default') return;
    setProfiles((cur) => cur.filter((p) => p.id !== profileId));
    try {
      window.localStorage.removeItem(`praha.v2.profile.${profileId}.watchlist`);
      window.localStorage.removeItem(`praha.v2.profile.${profileId}.watchlist.reading`);
      window.localStorage.removeItem(`praha.v2.profile.${profileId}.history`);
      window.localStorage.removeItem(`praha.v2.profile.${profileId}.home-rows`);
      window.localStorage.removeItem(`praha.v2.profile.${profileId}.preferred-source`);
    } catch { /* ignore */ }
    if (activeProfileId === profileId) setActiveProfileId('default');
    notify('Profile deleted.');
  };

  // Backup Export & Import
  const handleExportBackup = async () => {
    if (!window.confirm('This backup can contain API keys, tokens, addon URLs and scraper settings. Anyone with the file can read them. Export only to a trusted location. Continue?')) return;
    const profileData: PrahaBackupBundle['profileData'] = {};
    profiles.forEach((prof) => {
      const wKey = prof.id === 'default' ? 'praha.v2.watchlist' : `praha.v2.profile.${prof.id}.watchlist`;
      const hKey = prof.id === 'default' ? 'praha.v2.history' : `praha.v2.profile.${prof.id}.history`;
      try {
        profileData[prof.id] = {
          watchlist: JSON.parse(window.localStorage.getItem(wKey) || '[]'),
          history: JSON.parse(window.localStorage.getItem(hKey) || '[]'),
          homeRows: normalizeHomeRows(JSON.parse(window.localStorage.getItem(`praha.v2.profile.${prof.id}.home-rows`) || 'null')),
          preferredSource: JSON.parse(window.localStorage.getItem(`praha.v2.profile.${prof.id}.preferred-source`) || '""'),
        };
      } catch {
        profileData[prof.id] = { watchlist: [], history: [] };
      }
    });

    const bundle = createBackupBundle({
      settings,
      addons,
      repositories,
      nuvioSettings,
      profiles,
      activeProfileId: activeProfile.id,
      profileData,
    });
    const filename = `praha-stream-backup-${new Date().toISOString().slice(0, 10)}.json`;
    const mode = await exportBackupFile(filename, JSON.stringify(bundle, null, 2));
    notify(mode === 'shared' ? 'Backup ready to share or save.' : `Backup exported as ${filename}.`, 'success');
  };

  const handleImportBackup = async (file: File) => {
    try {
      const text = await file.text();
      const restored = validateAndParseBackup(text);
      if (!window.confirm('Restore this backup? It replaces local settings, sources and profile data. Only import a file you trust; it may contain executable scraper code and credentials.')) return;
      setSettings(normalizeSettings(restored.settings));
      setAddons(restored.addons);
      setRepositories(restored.repositories);
      setNuvioSettings(restored.nuvioSettings || {});
      setProfiles(restored.profiles);

      Object.entries(restored.profileData).forEach(([profId, data]) => {
        const wKey = profId === 'default' ? 'praha.v2.watchlist' : `praha.v2.profile.${profId}.watchlist`;
        const hKey = profId === 'default' ? 'praha.v2.history' : `praha.v2.profile.${profId}.history`;
        window.localStorage.setItem(wKey, JSON.stringify(data.watchlist || []));
        window.localStorage.setItem(hKey, JSON.stringify(data.history || []));
        if (data.homeRows) window.localStorage.setItem(`praha.v2.profile.${profId}.home-rows`, JSON.stringify(normalizeHomeRows(data.homeRows)));
        if (typeof data.preferredSource === 'string') window.localStorage.setItem(`praha.v2.profile.${profId}.preferred-source`, JSON.stringify(data.preferredSource));
      });

      setActiveProfileId(restored.activeProfileId);
      const currentProfData = restored.profileData[restored.activeProfileId];
      if (currentProfData && restored.activeProfileId === activeProfile.id) {
        if (currentProfData.homeRows) setHomeRows(normalizeHomeRows(currentProfData.homeRows));
        if (typeof currentProfData.preferredSource === 'string') setPreferredSource(currentProfData.preferredSource);
        setWatchlist(currentProfData.watchlist || []);
        setHistory(currentProfData.history || []);
      }
      notify('Backup restored! Sources, profiles, library, and settings are active.', 'success');
    } catch (error) {
      notify(error instanceof Error ? error.message : 'Could not import backup file.', 'error');
    }
  };

  const updateReadingAdultMode = (mode: AppSettings['nsfw']) => {
    if (confirmAdultMode(mode)) setSettings((current) => ({ ...current, nsfw: mode }));
  };

  let page: React.ReactNode;
  if (view === 'home') {
    page = (
      <HomeView
        catalog={catalog}
        jellyfinSnapshot={jellyfinSnapshot?.profileId === activeProfile.id ? jellyfinSnapshot : null}
        loading={catalogState === 'loading'}
        error={catalogError}
        tmdbReady={tmdbReady}
        history={recentTitles}
        watchlist={watchlist}
        addons={allAddons}
        repositories={repositories}
        onSelect={openDetails}
        onPlay={(item) => openSources(item)}
        onEmbeddedPlayers={openEmbeddedPlayers}
            onOpenPerson={(personId, personName) => setPersonModal({ id: personId, name: personName })}
        onResumeEntry={resumeWatchEntry}
        onRemoveHistory={removeHistoryEntry}
        onToggleWatchlist={(item) => toggleWatchlist(item)}
        onOpenExtensions={() => navigate('extensions')}
        onOpenLibrary={() => navigate('library')}
        onOpenSettings={() => navigate('settings')}
        onRetry={loadCatalog}
        compact={settings.compactCards}
        homeRows={homeRows}
        onHomeRowsChange={setHomeRows}
        imdxSpotlight={imdxSpotlight}
        imdxEnabled={imdxEnabled}
      />
    );
  } else if (view === 'anime') {
    page = (
      <AnimeView
        query={query}
        watchlist={watchlist}
        compact={settings.compactCards}
        imdx={settings.imdx}
        onSelect={openDetails}
        onPlay={(item) => openSources(item)}
        onEmbeddedPlayers={openEmbeddedPlayers}
        onToggleWatchlist={(item) => toggleWatchlist(item)}
        onOpenSettings={() => navigate('settings')}
        onClearSearch={() => setQuery('')}
      />
    );
  } else if (view === 'sanka') {
    page = (
      <ReadingExtensionPicker
        key="comics-extensions"
        mode="comics"
        adultMode={effectiveNsfwMode(settings, activeProfile)}
        savedReading={savedReading}
        onToggleReading={toggleReading}
        onSaveReading={saveReading}
      >
        <SankaExplorer
          adultMode={effectiveNsfwMode(settings, activeProfile)}
          onAdultMode={activeProfile.isKids ? undefined : updateReadingAdultMode}
          savedReading={savedReading}
          onToggleReading={toggleReading}
          onSaveReading={saveReading}
          openReading={readingTarget?.kind === 'sanka' ? readingTarget : null}
          prefillQuery={searchPrefill?.view === 'sanka' ? searchPrefill.term : undefined}
        />
      </ReadingExtensionPicker>
    );
  } else if (view === 'manga') {
    page = (
      <MangaView
        adultMode={effectiveNsfwMode(settings, activeProfile)}
        onAdultMode={activeProfile.isKids ? undefined : updateReadingAdultMode}
        savedReading={savedReading}
        onToggleReading={toggleReading}
        onSaveReading={saveReading}
        openReading={readingTarget?.kind === 'manga' ? readingTarget : null}
        prefillQuery={searchPrefill?.view === 'manga' ? searchPrefill.term : undefined}
      />
    );
  } else if (view === 'livetv') {
    page = (
      <LiveTvView
        playerSettings={settings.player}
        onPlayerSettingsChange={updatePlayerSettings}
        onPlayStream={(playback) => {
          // Record where playback started so closing the player lands back on
          // Live TV with the same channel list, not on Home.
          rememberPlaybackOrigin(null);
          playbackPositionRef.current = 0;
          latestProgressRef.current = null;
          lastProgressFlushRef.current = 0;
          // A live channel opens the channel player (`LiveTvPlayerPage`); a
          // portal's film or episode is VOD and belongs to the film player,
          // which is exactly the split VyseTV makes in `iptv_playback.dart`.
          setPlayer({
            media: playback.media,
            stream: playback.stream,
            initialTime: 0,
            iptv: playback,
          });
        }}
      />
    );
  } else if (view === 'shorts') {
    page = (
      <React.Suspense fallback={<p role="status">Loading…</p>}>
        <ShortsView
          addons={allAddons}
          onInstallAddon={(addon) => setAddons((existing) => (
            existing.some((entry) => entry.manifestUrl === addon.manifestUrl) ? existing : [...existing, addon]
          ))}
          onPlay={(item) => openSources(item)}
          onOpenDetails={(item) => openDetails(item)}
        />
      </React.Suspense>
    );
  } else if (view === 'radio') {
    page = (
      <React.Suspense fallback={<p role="status">Loading…</p>}>
        <RadioView />
      </React.Suspense>
    );
  } else if (view === 'audiobooks') {
    page = <AudiobooksView />;
  } else if (view === 'calendar') {
    page = <CalendarView onOpenMedia={(item) => openSources(item)} />;
  } else if (view === 'novels') {
    page = <NovelsView adultMode={effectiveNsfwMode(settings, activeProfile)} />;
  } else if (view === 'video-downloads' || view === 'dubbing' || view === 'telegram') {
    page = <React.Suspense fallback={<p role="status">Loading…</p>}>
      {view === 'video-downloads' ? <VideoDownloadsView />
        : view === 'dubbing' ? <DubStudioView />
          : <TelegramView key={activeProfile.id} profileId={activeProfile.id} onPlay={playExplorerStream} />}
    </React.Suspense>;
  } else if (view === 'books') {
    page = (
      <ReadingExtensionPicker key="books-extensions" mode="books" adultMode={effectiveNsfwMode(settings, activeProfile)}>
        <BooksView
          savedReading={savedReading}
          onToggleReading={toggleReading}
          onSaveReading={saveReading}
          openReading={readingTarget?.kind === 'books' ? readingTarget : null}
          compact={settings.compactCards}
          prefillQuery={searchPrefill?.view === 'books' ? searchPrefill.term : undefined}
        />
      </ReadingExtensionPicker>
    );
  } else if (view === 'music') {
    page = (
      <MusicView
        prefillQuery={searchPrefill?.view === 'music' ? searchPrefill.term : undefined}
      />
    );
  } else if (view === 'flow') {
    page = (
      <FlowView
        onPlay={playExplorerStream}
        onEmbed={openEmbeddedPlayers}
        compact={settings.compactCards}
      />
    );
  } else if (view === 'discover') {
    page = (
      <DiscoverView
        items={discoverItems}
        loading={discoverLoading}
        loadingMore={discoverLoadingMore}
        hasMore={discoverHasMore}
        error={discoverError}
        query={query}
        filters={discoverFilters}
        onFiltersChange={setDiscoverFilters}
        onLoadMore={loadMoreDiscover}
        watchlist={watchlist}
        tmdbReady={tmdbReady}
        imdxEnabled={imdxEnabled}
        onSelect={openDetails}
        onToggleWatchlist={(item) => toggleWatchlist(item)}
        onClearSearch={() => setQuery('')}
        onOpenSettings={() => navigate('settings')}
        compact={settings.compactCards}
        musicResults={discoverExtras?.music}
        bookResults={discoverExtras?.books}
        onOpenBook={(item) => { navigate('books'); setReadingTarget({ kind: 'books', item }); }}
        onSaveBook={(item) => saveReading({ kind: 'books', item })}
        onOpenInTab={(target) => {
          setSearchPrefill({ view: target, term: query.trim() });
          navigate(target);
        }}
        onPrefillSearch={(term) => setQuery(term)}
      />
    );
  } else if (view === 'library') {
    page = (
      <LibraryView
        savedReading={savedReading}
        onToggleReading={toggleReading}
        onOpenReading={(entry) => { navigate(entry.kind); setReadingTarget(entry); }}
        watchlist={watchlist}
        history={recentTitles}
        profileName={activeProfile.name}
        onSelect={openDetails}
        onPlay={(item) => openSources(item)}
        onResumeEntry={resumeWatchEntry}
        onRemoveHistory={removeHistoryEntry}
        onToggleWatchlist={(item) => toggleWatchlist(item)}
        onExplore={() => navigate('discover')}
        onClearHistory={() => {
          if (!window.confirm('Clear your entire watch history? This cannot be undone.')) return;
          setHistory([]);
          notify('Watch history cleared.');
        }}
        compact={settings.compactCards}
      />
    );
  } else if (view === 'explore') {
    page = (
      <ExploreView
        addons={allAddons}
        repositories={repositories}
        watchlist={watchlist}
        compact={settings.compactCards}
        preferredLanguage={settings.preferredLanguage}
        onToggleWatchlist={(item) => toggleWatchlist(item)}
        onPlay={playExplorerStream}
        onOpenExtensions={() => navigate('extensions')}
      />
    );
  } else if (view === 'cloudstream') {
    page = (
      <CloudStreamView
        onOpenItem={openCloudStreamItem}
        onSaveItem={(item) => void openCloudStreamItem(item, true)}
        notify={notify}
      />
    );
  } else if (view === 'collections') {
    page = <CollectionsView tmdbReady={tmdbReady} watchlist={watchlist} onSelect={openDetails}
      onToggleWatchlist={toggleWatchlist} onOpenSettings={() => navigate('settings')} />;
  } else if (view === 'extensions') {
    page = (
      <ExtensionsView
        addons={addons}
        repositories={repositories}
        pluginRepositories={pluginRepositories}
        nuvioSettings={nuvioSettings}
        settings={settings}
        profile={activeProfile}
        setAddons={setAddons}
        setRepositories={setRepositories}
        setPluginRepositories={setPluginRepositories}
        setNuvioSettings={setNuvioSettings}
        notify={notify}
        onOpenCloudStream={() => navigate('cloudstream')}
        onOpenHikari={(item) => {
          const first = item.hikari?.episodes[0];
          openSources(item, first?.season, first?.number, first?.name);
        }}
        onOpenRuleScraper={(item) => {
          const first = item.ruleScraper?.episodes[0];
          openSources(item, first?.season, first?.number, first?.name);
        }}
      />
    );
  } else {
    page = (
      <SettingsView
        settings={settings}
        jellyfinSnapshot={jellyfinSnapshot?.profileId === activeProfile.id ? jellyfinSnapshot : null}
        onJellyfinSnapshotChange={(snapshot) => setJellyfinSnapshot(snapshot ? { ...snapshot, profileId: activeProfile.id } : null)}
        onChange={setSettings}
        onReset={() => {
          if (!window.confirm('Reset preferences to defaults? Profiles, addons and your TMDB API key are kept. Debrid and Trakt/Simkl tokens, DNS/VPN, player and appearance settings return to defaults.')) return;
          setSettings({ ...DEFAULT_SETTINGS, tmdbApiKey: settings.tmdbApiKey || '' });
          notify('Preferences reset. Your TMDB API key was kept.', 'success');
        }}
        addons={addons}
        repositories={repositories}
        profiles={profiles}
        activeProfile={activeProfile}
        onSelectProfile={(id) => requestProfileSwitch(id)}
        onCreateProfile={createProfile}
        onDeleteProfile={deleteProfile}
        onUpdateProfile={updateProfile}
        onOpenProfilePicker={() => setProfileSwitcherOpen(true)}
        onExportBackup={handleExportBackup}
        onImportBackup={handleImportBackup}
        onCheckUpdates={manualCheckUpdates}
      />
    );
  }

  const handleCompleteProfileGate = (profileId: string) => {
    requestProfileSwitch(profileId);
  };

  return (
    <MusicPlayerProvider>
      {/* Main app navigation and pages — completely hidden when player is active to prevent transparency bleed and ghost clicks */}
      {profilePickerCompleted && (
        <div
          className={`app-navigation-container ${player ? 'player-active-hidden' : ''}`}
          style={player ? { display: 'none' } : undefined}
          aria-hidden={Boolean(player)}
        >
          <Navigation
            view={view}
            onNavigate={navigate}
            query={query}
            onQueryChange={setQuery}
            onSearch={() => navigate('discover')}
            sourceCount={activeSourceCount}
            profiles={profiles}
            activeProfile={activeProfile}
            onSelectProfile={(id) => requestProfileSwitch(id)}
            onOpenProfilePicker={() => setProfileSwitcherOpen(true)}
          >
            {page}
          </Navigation>
        </div>
      )}

      {showProfileGate && (
        <ProfilePicker
          profiles={profiles.length ? profiles : [DEFAULT_PROFILE]}
          activeProfile={activeProfile}
          onContinue={handleCompleteProfileGate}
          onCreateProfile={createProfile}
          onUpdateProfile={updateProfile}
          onDeleteProfile={deleteProfile}
          canDismiss={profileSwitcherOpen && profilePickerCompleted}
          onDismiss={() => setProfileSwitcherOpen(false)}
        />
      )}

      {selected && !player && (
        <DetailsModal
          item={selected}
          tmdbEpisodesEnabled={settings.tmdbEnrichment.enabled && settings.tmdbEnrichment.episodes}
          mdblistApiKey={settings.mdblist.apiKey}
          watchlist={watchlist}
          history={history}
          onClose={() => setSelected(null)}
          onPlay={openSources}
          onEmbeddedPlayers={openEmbeddedPlayers}
          onSelectRecommendation={openDetails}
          onToggleWatchlist={toggleWatchlist}
          onUpdateStatus={updateWatchlistStatus}
          inWatchlist={watchlist.some((item) => item.id === selected.id)}
        />
      )}

      {embedState && <EmbedModal key={JSON.stringify([embedState.media.id, embedState.season, embedState.episode])} suspended={Boolean(player)} media={embedState.media} initialSeason={embedState.season} initialEpisode={embedState.episode} lastSource={lastSourceFor(embedState.media)} onClose={() => setEmbedState(null)} onPlay={playStreamFromEmbed} />}

      {sourceState && (
        <SourceModal
          key={JSON.stringify([sourceState.media.id, sourceState.season, sourceState.episode, Boolean(sourceState.retryStream)])}
          media={sourceState.media}
          initialSeason={sourceState.season}
          initialEpisode={sourceState.episode}
          initialEpisodeTitle={sourceState.episodeTitle}
          addons={allAddons}
          repositories={repositories}
          pluginRepositories={pluginRepositories}
          nuvioSettings={nuvioSettings}
          tmdbApiKey={settings.tmdbApiKey}
          preferredLanguage={settings.preferredLanguage}
          preferredSource={preferredSource}
          lastSource={lastSourceFor(sourceState.media)}
          retryStream={sourceState.retryStream}
          onResume={(stream) => {
            const { media, season, episode, episodeTitle } = sourceState;
            rememberPlaybackOrigin(null);
            setSourceState(null);
            startVideo({ media, stream, season, episode, episodeTitle }, 96);
          }}
          onPreferredSourceChange={setPreferredSource}
          onClose={() => setSourceState(null)}
          onOpenEmbedded={(season, episode) => {
            setEmbedState({ media: sourceState.media, season, episode });
            setSourceState(null);
          }}
          onOpenExtensions={() => { setSourceState(null); navigate('extensions'); }}
          onPlay={playStream}
          suspended={Boolean(player)}
        />
      )}

      {player && player.iptv?.live.live && (
        <React.Suspense fallback={<div className="player-backdrop"><div className="player-loading"><span className="brand-mark"><span /></span><p>Tuning in…</p></div></div>}>
          <LiveTvPlayer
            playback={player.iptv}
            settings={settings.player}
            onSettingsChange={updatePlayerSettings}
            autoplay={settings.autoplay}
            onNotice={notify}
            onClose={closePlayer}
          />
        </React.Suspense>
      )}

      {player && !player.iptv?.live.live && (
        <React.Suspense fallback={<div className="player-backdrop"><div className="player-loading"><span className="brand-mark"><span /></span><p>Preparing your stream…</p></div></div>}>
          <PlayerModal
            key={playerIdentity || undefined}
            media={player.media}
            stream={player.stream}
            season={player.season}
            episode={player.episode}
            episodeTitle={player.episodeTitle}
            initialTime={player.initialTime}
            addons={addons}
            debrid={settings.debrid}
            preferNativeProxy={settings.preferNativeProxy}
            autoplay={settings.autoplay}
            playerSettings={settings.player}
            onPlayerSettingsChange={updatePlayerSettings}
            onZapChannel={zapIptvChannel}
            onTryAnother={player.alternatives?.length ? () => {
              const [next, ...remaining] = player.alternatives!;
              const initialTime = playbackPositionRef.current;
              upsertHistory({ ...player, ...latestProgressRef.current, stream: next, currentTime: initialTime });
              latestProgressRef.current = null;
              lastProgressFlushRef.current = 0;
              setPlayer({ ...player, stream: next, alternatives: remaining, initialTime });
              notify(`Trying ${next.sourceName}…`);
            } : undefined}
            onFindSources={(afterError) => {
              const { media, season, episode, episodeTitle } = player;
              closePlayer();
              openSources(media, season, episode, episodeTitle, afterError && player.resumeSourceOnError ? player.stream : undefined);
            }}
            onProgress={handlePlayerProgress}
            onNextEpisode={player.media.type === 'series' && player.season && player.episode ? handleNextEpisode : undefined}
            onPreloadNextEpisode={player.media.type === 'series' ? preloadNextEpisode : undefined}
            nextEpisodeLoading={nextEpisodeLoading}
            onOpenSettings={() => navigate('settings')}
            onClose={closePlayer}
          />
        </React.Suspense>
      )}

      {availableUpdate && (
        <UpdateModal
          update={availableUpdate}
          onClose={() => setAvailableUpdate(null)}
        />
      )}

      {personModal && (
        <PersonModal
          personId={personModal.id}
          name={personModal.name}
          onClose={() => setPersonModal(null)}
          onSelect={(item) => { setPersonModal(null); openDetails(item); }}
          watchlist={watchlist}
          onToggleWatchlist={(item) => toggleWatchlist(item)}
          compact={settings.compactCards}
        />
      )}

      {pinGateProfile && (
        <ProfilePinGate
          profile={pinGateProfile}
          onLegacyUnlock={(pin) => {
            // Fire-and-forget: the unlock must not wait on the re-hash, and a
            // failure here only means the old digest stays for another attempt.
            void hashPin(pin)
              .then((pinHash) => setProfiles((cur) => cur.map((prof) => (
                prof.id === pinGateProfile.id ? { ...prof, pinHash } : prof
              ))))
              .catch(() => { /* keep the existing hash */ });
          }}
          onUnlocked={() => {
            const targetId = pendingPinProfileRef.current || pinGateProfile.id;
            pendingPinProfileRef.current = null;
            commitProfileSwitch(targetId);
            setPinGateProfile(null);
          }}
          onCancel={() => {
            pendingPinProfileRef.current = null;
            setPinGateProfile(null);
          }}
        />
      )}

      {toast && (
        <div className={`toast toast-${toast.tone}`} role="status">
          {toast.tone === 'success' ? <CheckCircle2 size={18} /> : toast.tone === 'error' ? <CircleAlert size={18} /> : <Info size={18} />}
          <span>{toast.message}</span>
          <button onClick={() => setToast(null)} aria-label="Dismiss notification"><X size={15} /></button>
        </div>
      )}

      <MusicPlayerBar hidden={Boolean(player)} />
      <NowPlayingSheet />
    </MusicPlayerProvider>
  );
};

export default App;
