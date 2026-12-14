import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  Activity, AudioLines, Captions, CaptionsOff, Cast, Check, ChevronLeft, ChevronRight,
  CirclePlay, CircleX, ExternalLink, FastForward, Gauge, Keyboard, Link, Maximize, Minimize, Pause,
  PictureInPicture2, Play, Repeat, Repeat1, RotateCcw, Scissors, Settings2,
  SkipBack, SkipForward, SlidersHorizontal, Smartphone, Sun, Upload, Volume1, Volume2, VolumeX, X,
} from 'lucide-react';
import type { IntroSegment, MediaItem, PlayerEngineId, PlayerSettings, StreamResult, StreamSubtitle } from '../../types';
import { parseLocalSubtitleFile, prepareSubtitleUrl } from '../../services/subtitleService';
import {
  extractStreamHeaders, isAndroidApp,
  openExternalPlayer, openNativeSubtitlePicker, setImmersiveFullscreen,
} from '../../services/androidBridge';
import { mpvEngine } from '../../services/mpvEngine';
import { mpvAvailable } from '../../services/mpvBridge';
import { media3Available } from '../../services/media3Bridge';
import AudioSubtitleDialog from './AudioSubtitleDialog';
import PlayerDubbing from './PlayerDubbing';
import { clamp, formatBitrate, formatBytes, formatSpeed, formatTime, streamHost } from './format';
import { SHORTCUTS, SHORTCUT_GROUPS } from './shortcuts';
import { getTheme, PLAYBACK_SPEEDS } from './themes';
import { useMpvEngine } from './useMpvEngine';
import { mediaErrorMessage, MAX_STALL_RETRIES } from './recovery';
import './mpv-player.css';
import {
  DEFAULT_SUBTITLE_STYLE, PLAYER_SHADERS, SUBTITLE_DELAY_STEP, SUBTITLE_STYLE_LIMITS,
  chapterAt, chapterMarks, clampSubtitleDelay, clampSubtitleStyle, formatRefreshMatch,
  formatSubtitleDelay, refreshRateFor, shaderChain, stepSubtitleDelay, subtitleStyleProperties,
  type PlayerChapter, type PlayerShaderId, type SubtitleStyle,
} from '../../services/playerExtras';
import { mpvShaderDir } from '../../services/mpvBridge';

type MenuId = 'speed' | 'quality' | 'audio' | 'subs' | 'dub' | 'settings' | 'help' | null;

/**
 * Converted subtitle URLs, keyed by source URL + timing offset.
 *
 * Subtitle addons answer a second or two after the player mounts, so the
 * conversion effect below runs more than once for the same source. Without a
 * cache every run re-downloaded and re-encoded every track; with it, only new
 * tracks cost anything. The cached blob URLs are owned here (bounded, evicting
 * oldest first) rather than revoked on effect cleanup, because a later run
 * legitimately reuses them.
 */
const VTT_CACHE_LIMIT = 40;
const vttUrlCache = new Map<string, string>();
/** Fallback for jsdom/older engines where `URL.createObjectURL` is missing. */
const EMPTY_VTT_DATA_URL = 'data:text/vtt;charset=utf-8,WEBVTT%0A';
/**
 * Placeholder source for tracks that have not been converted yet. It must be a
 * real URL: an empty `src` makes the browser re-request the page itself.
 */
const EMPTY_VTT_URL = (() => {
  if (typeof URL === 'undefined' || typeof Blob === 'undefined' || typeof URL.createObjectURL !== 'function') {
    return EMPTY_VTT_DATA_URL;
  }
  try {
    return URL.createObjectURL(new Blob(['WEBVTT\n'], { type: 'text/vtt' }));
  } catch {
    return EMPTY_VTT_DATA_URL;
  }
})();

function cacheVttUrl(key: string, url: string): string {
  vttUrlCache.set(key, url);
  if (vttUrlCache.size > VTT_CACHE_LIMIT) {
    const oldestKey = vttUrlCache.keys().next().value;
    if (oldestKey !== undefined && oldestKey !== key) {
      const stale = vttUrlCache.get(oldestKey);
      vttUrlCache.delete(oldestKey);
      if (stale?.startsWith('blob:') && typeof URL !== 'undefined' && typeof URL.revokeObjectURL === 'function') {
        try { URL.revokeObjectURL(stale); } catch { /* already gone */ }
      }
    }
  }
  return url;
}

const PlayerMenu: React.FC<{ id: Exclude<MenuId, null>; title: string; active: MenuId; close: () => void; children: React.ReactNode }> = ({ id, title, active, close, children }) => (
  <div className={`mpv-menu ${active === id ? 'open' : ''}`} role="dialog" aria-label={title} onClick={(event) => event.stopPropagation()}>
    <header><span>{title}</span><button onClick={close} aria-label="Close menu"><X size={14} /></button></header>
    <div className="mpv-menu-body">{children}</div>
  </div>
);


interface MpvPlayerProps {
  stream: StreamResult;
  effectiveUrl: string;
  /** In-app P2P blob streams must use the web engine (mpv/Media3 cannot read blob:). */
  forceWebEngine?: boolean;
  /** Preferred native engine on Android; falls back automatically. */
  playerEngine?: PlayerEngineId;
  externalSubtitles?: StreamSubtitle[];
  introSegments?: IntroSegment[];
  initialTime?: number;
  media?: MediaItem;
  season?: number;
  episode?: number;
  episodeTitle?: string;
  nextEpisodeLabel?: string;
  onNextEpisode?: () => void;
  onPreloadNextEpisode?: () => void;
  nextEpisodeLoading?: boolean;
  onProgress?: (currentTime: number, duration: number) => void;
  autoplay: boolean;
  settings: PlayerSettings;
  onSettingsChange: (patch: Partial<PlayerSettings>) => void;
  onRequestClose: () => void;
  onTryAnother?: () => void;
  onFindSources?: (afterError?: boolean) => void;
}

// Shared empty defaults. A `= []` default in the destructuring below allocates
// a fresh array on every render, which is harmless for `introSegments` but not
// for `externalSubtitles`: it feeds the `rawSubtitles` memo, which feeds the
// subtitle-conversion effect, which calls `setPreparedSubtitles(...)`. A new
// identity each render keeps that chain dirty and re-renders forever — the
// player never paints. Hoisting the constants keeps identity stable.
const NO_SUBTITLES: StreamSubtitle[] = [];
const NO_INTRO_SEGMENTS: IntroSegment[] = [];

const MpvPlayer: React.FC<MpvPlayerProps> = ({
  stream,
  effectiveUrl,
  forceWebEngine = false,
  playerEngine = 'mpv' as PlayerEngineId,
  externalSubtitles = NO_SUBTITLES,
  introSegments = NO_INTRO_SEGMENTS,
  initialTime = 0,
  media,
  season,
  episode,
  episodeTitle,
  nextEpisodeLabel,
  onNextEpisode,
  nextEpisodeLoading = false,
  onPreloadNextEpisode,
  onProgress,
  autoplay,
  settings,
  onSettingsChange,
  onRequestClose,
  onTryAnother,
  onFindSources,
}) => {
  const stageRef = useRef<HTMLDivElement | null>(null);
  const seekRef = useRef<HTMLDivElement | null>(null);
  // ── The six extras ──
  // Chapter marks, a subtitle delay and style, a shader chain and the display's
  // rate. Each one is a value the player already knows how to apply; the state
  // here only remembers what the viewer picked, so a restart keeps it.
  const [chapters, setChapters] = useState<PlayerChapter[]>([]);
  const [subtitleDelay, setSubtitleDelay] = useState(0);
  const [subtitleStyle, setSubtitleStyle] = useState<SubtitleStyle>(DEFAULT_SUBTITLE_STYLE);
  const [shaders, setShaders] = useState<PlayerShaderId[]>([]);
  const [matchRefreshRate, setMatchRefreshRate] = useState(false);
  const [frameRate, setFrameRate] = useState(0);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const hideTimer = useRef<number | null>(null);
  const longPressTimer = useRef<number | null>(null);
  const speedBoostRef = useRef<number | null>(null);
  const gestureRef = useRef<{ x: number; y: number; mode: 'none' | 'seek' | 'volume' | 'brightness'; base: number } | null>(null);
  const tapRef = useRef<{ time: number; zone: 'left' | 'center' | 'right' } | null>(null);
  const lastTapRef = useRef<{ time: number; zone: 'left' | 'center' | 'right' } | null>(null);
  const seekChainRef = useRef<{ side: 'left' | 'right'; amount: number; last: number } | null>(null);
  const osdTimer = useRef<number | null>(null);

  const [fatal, setFatal] = useState('');
  // Auto-recovery (port of PlayTorrio): when playback fatals, open the source
  // list automatically once per stream — faster than reading buttons.
  const autoRecoveredRef = useRef<string | null>(null);
  useEffect(() => { setFatal(''); }, [effectiveUrl]);
  const [controlsVisible, setControlsVisible] = useState(true);
  const [menu, setMenu] = useState<MenuId>(null);
  const [osd, setOsd] = useState('');
  const [scrub, setScrub] = useState<{ ratio: number; seconds: number } | null>(null);
  const [gestureLabel, setGestureLabel] = useState('');
  const [gestureHud, setGestureHud] = useState<{ mode: 'volume' | 'brightness'; level: number; fill: number } | null>(null);
  const [ripple, setRipple] = useState<{ id: number; side: 'left' | 'right'; label: string } | null>(null);
  const [statsOpen, setStatsOpen] = useState(settings.stats);
  const [isFullscreen, setIsFullscreen] = useState(false);
  const [localSubs, setLocalSubs] = useState<StreamSubtitle[]>([]);
  const [preparedSubtitles, setPreparedSubtitles] = useState<StreamSubtitle[]>([]);
  const [resumeBanner, setResumeBanner] = useState(initialTime > 5);
  const [upNextDismissed, setUpNextDismissed] = useState(false);
  const [audioSubDialogOpen, setAudioSubDialogOpen] = useState(false);
  const [audioSubDialogTab, setAudioSubDialogTab] = useState<'audio' | 'subs'>('audio');
  const [aspectFit, setAspectFit] = useState<'contain' | 'cover' | 'fill'>('contain');
  const [audioOnly, setAudioOnly] = useState(false);

  const displayTitle = useMemo(() => {
    if (!media) return stream.title;
    if (media.type === 'series' && season) {
      return `${media.title} · S${season} E${episode || 1}${episodeTitle ? ` — ${episodeTitle}` : ''}`;
    }
    return media.title;
  }, [media, season, episode, episodeTitle, stream.title]);

  const rawSubtitles = useMemo(() => {
    const merged: StreamSubtitle[] = [];
    const seen = new Set<string>();
    [...(stream.subtitles || []), ...externalSubtitles, ...localSubs].forEach((sub) => {
      if (!sub?.url || seen.has(sub.url)) return;
      seen.add(sub.url);
      merged.push(sub);
    });
    return merged;
  }, [stream.subtitles, externalSubtitles, localSubs]);

  // Convert SRT/ASS tracks to WebVTT and apply user timing offset (`subtitleOffset`).
  //
  // Two separate problems used to live here.
  //
  // 1. A source can expose 20-30 subtitle tracks and every one was fetched and
  //    re-encoded the moment the player mounted — dozens of parallel downloads
  //    landing exactly while the video was starting, which is a big part of why
  //    opening the player felt frozen. Now the list is published at once (the
  //    menu shows every track, and track indices stay stable) with placeholder
  //    sources, and the real conversion runs afterwards a few at a time. Under a
  //    native engine it is delayed further still, since mpv/Media3 render
  //    subtitles themselves.
  // 2. Subtitle addons answer a second or two after mount, so this effect used
  //    to re-run and re-convert everything from scratch. Converted URLs are now
  //    cached by source URL + offset, making later runs nearly free.
  useEffect(() => {
    let active = true;
    // mpv and Media3 draw their own subtitles, so the web <track> pipeline is
    // only a fallback there — and even then only if playback falls back to the
    // web engine. Delay it rather than skip it, so a fallback has tracks ready.
    //
    // `nativeActive` is state, but it flips *after* this effect has run for the
    // first time (the session attaches asynchronously). Treat "native is
    // available on this platform" as the passivity signal instead, which is
    // known synchronously: on the web it is false and conversion starts now.
    const nativePassive = !forceWebEngine && (mpvAvailable() || media3Available());
    const all = rawSubtitles.slice(0, 20);
    const offset = settings.subtitleOffset || 0;
    const cacheKey = (sub: StreamSubtitle) => `${offset}|${sub.url}`;

    // Publish the full list at once with placeholder sources: the menu then
    // shows every track immediately and the <track> indices stay stable while
    // the real files convert underneath.
    setPreparedSubtitles(all.map((sub) => ({
      ...sub,
      url: vttUrlCache.get(cacheKey(sub)) || EMPTY_VTT_URL,
    })));

    const convertOne = async (sub: StreamSubtitle): Promise<string> => {
      const key = cacheKey(sub);
      const cached = vttUrlCache.get(key);
      if (cached) return cached;
      try {
        const vttUrl = await prepareSubtitleUrl(sub, offset);
        return cacheVttUrl(key, vttUrl);
      } catch {
        return sub.url;
      }
    };

    const run = async () => {
      if (nativePassive) {
        await new Promise((resolve) => window.setTimeout(resolve, 2500));
        if (!active) return;
      }
      const convertMissing = (indexes: number[]) => Promise.all(indexes.map(async (index) => {
        const sub = all[index];
        if (vttUrlCache.has(cacheKey(sub))) return null;
        return { index, url: await convertOne(sub) };
      }));

      // Only tracks without a cached conversion are fetched, three at a time.
      // Cached ones were already published above, so they cost nothing.
      const pending = all
        .map((sub, index) => (vttUrlCache.has(cacheKey(sub)) ? -1 : index))
        .filter((index) => index >= 0);
      for (let i = 0; i < pending.length && active; i += 3) {
        if (i > 0) {
          await new Promise((resolve) => window.setTimeout(resolve, nativePassive ? 1200 : 400));
          if (!active) return;
        }
        const done = (await convertMissing(pending.slice(i, i + 3))).filter(Boolean) as Array<{ index: number; url: string }>;
        if (!active || !done.length) continue;
        // Replacing a <track> src resets its mode, which would silently switch
        // subtitles back off — note which tracks are showing first, then reassert.
        const video = videoRef.current;
        const showing = done
          .filter(({ index }) => video?.textTracks[index]?.mode === 'showing')
          .map(({ index }) => index);
        setPreparedSubtitles((current) => {
          const next = current.slice();
          done.forEach(({ index, url }) => {
            if (index < next.length) next[index] = { ...all[index], url };
          });
          return next;
        });
        if (video && showing.length) {
          const reassert = () => showing.forEach((index) => {
            const track = video.textTracks[index];
            if (track) track.mode = 'showing';
          });
          reassert();
          window.setTimeout(() => { if (active) reassert(); }, 200);
        }
      }
    };
    void run();

    return () => { active = false; };
  }, [rawSubtitles, settings.subtitleOffset, forceWebEngine]);

  useEffect(() => {
    setResumeBanner(initialTime > 5);
    if (initialTime <= 5) return;
    const timer = window.setTimeout(() => setResumeBanner(false), 7500);
    return () => window.clearTimeout(timer);
  }, [initialTime, effectiveUrl]);

  useEffect(() => {
    setUpNextDismissed(false);
  }, [effectiveUrl, season, episode]);

  const flash = useCallback((message: string) => {
    setOsd(message);
    if (osdTimer.current) window.clearTimeout(osdTimer.current);
    osdTimer.current = window.setTimeout(() => setOsd(''), 1200);
  }, []);

  useEffect(() => {
    const onVlcSubPicked = (e: Event) => {
      const detail = (e as CustomEvent).detail;
      if (detail?.name) {
        flash(`Loaded ${detail.name}`);
      }
    };
    window.addEventListener('praha:vlc-subtitle-picked', onVlcSubPicked);
    return () => window.removeEventListener('praha:vlc-subtitle-picked', onVlcSubPicked);
  }, [flash]);

  const handleLoadSubtitleFile = useCallback(() => {
    if (isAndroidApp()) {
      const launched = openNativeSubtitlePicker();
      if (!launched) fileInputRef.current?.click();
    } else {
      fileInputRef.current?.click();
    }
  }, []);

  const onFatalError = useCallback((message: string) => setFatal(message), []);

  const handleEnded = useCallback(() => {
    if (settings.autoNextEpisode && onNextEpisode) {
      onNextEpisode();
    }
  }, [settings.autoNextEpisode, onNextEpisode]);

  const mediaMeta = useMemo(() => (media ? { media, season, episode } : undefined), [media, season, episode]);

  const streamHeaders = useMemo(() => extractStreamHeaders(stream), [stream]);

  const engine = useMpvEngine({
    url: effectiveUrl,
    // Raw stream URL for the one-shot proxy→direct native fallback.
    fallbackUrl: stream.url && stream.url !== effectiveUrl ? stream.url : undefined,
    forceWebEngine,
    playerEngine,
    // Live sources get the frozen-stream watchdog in the engine.
    isLive: media?.source === 'iptv' || stream?.sourceType === 'iptv',
    streamFormat: stream.format,
    streamHeaders,
    subtitles: preparedSubtitles,
    autoplay,
    hasFatalError: Boolean(fatal),
    volume: settings.volume,
    speed: settings.speed,
    landscapeLock: settings.landscapeLock,
    initialTime,
    mediaMeta,
    onProgress,
    onEnded: handleEnded,
    onNextEpisode,
    onFatalError,
    onSettingsChange,
    // The hook has no toast of its own; the OSD is the player's own notice.
    onEngineFallback: (message) => flash(message),
    onNotice: flash,
  });
  const {
    videoRef, ready, waiting, playing, currentTime, duration, buffered, volume, muted, rate,
    levels, currentLevel, audioTracks, currentAudio, textTracks, currentText, stats, loop, canCast,
    nativeActive,
  } = engine;

  /**
   * Chapters and the frame rate arrive with the media, not with the rewrite:
   * libmpv knows both only after it has the file's metadata, so both are asked
   * for once playback starts and re-asked when the source changes.
   */
  useEffect(() => {
    if (!playing) return;
    let active = true;
    void Promise.resolve(engine.getChapters?.() ?? []).then((list) => { if (active) setChapters(list); });
    void Promise.resolve(engine.getPlaybackInfo?.() ?? null).then((info) => {
      if (!active || !info) return;
      setFrameRate(info.fps);
      // A refresh rate the panel can show evenly, and the same one again when
      // the viewer turns matching off: leaving the display at 24 Hz for the
      // rest of the session would judder every 60 fps channel after it.
      if (matchRefreshRate && info.fps > 0) {
        void engine.setRefreshRate?.(refreshRateFor(info.fps) ?? 0);
      }
    });
    return () => { active = false; };
    // `effectiveUrl` is the source: a new one is a new file with its own list.
  }, [playing, effectiveUrl, engine, matchRefreshRate]);

  /** The marks on the bar, recomputed only when the list or the length moves. */
  const marks = useMemo(() => chapterMarks(chapters, duration), [chapters, duration]);
  const chapterNow = useMemo(() => chapterAt(chapters, currentTime), [chapters, currentTime]);

  const shiftSubtitle = useCallback((direction: 1 | -1) => {
    setSubtitleDelay((delay) => {
      const next = stepSubtitleDelay(delay, direction);
      void engine.setSubtitleDelay?.(next);
      flash(`Subtitles ${formatSubtitleDelay(next)}`);
      return next;
    });
  }, [engine]);

  const applySubtitleStyle = useCallback((next: SubtitleStyle) => {
    const clamped = clampSubtitleStyle(next);
    setSubtitleStyle(clamped);
    void engine.setProperties?.(subtitleStyleProperties(clamped));
  }, [engine]);

  const toggleShader = useCallback((id: PlayerShaderId) => {
    setShaders((current) => {
      const next = current.includes(id) ? current.filter((entry) => entry !== id) : [...current, id];
      // The folder the native side unpacked the shaders into (`initialize`
      // answers it); a chain of bare names would be a path mpv cannot open.
      const dir = mpvShaderDir();
      const chain = dir ? shaderChain(next, (file) => `${dir}/${file}`) : undefined;
      void engine.setProperties?.({ 'glsl-shaders': chain ?? '' });
      return next;
    });
  }, [engine]);

  const toggleAspectFit = useCallback(() => {
    setAspectFit((curr) => {
      const next = curr === 'contain' ? 'cover' : curr === 'cover' ? 'fill' : 'contain';
      flash(next === 'contain' ? 'Aspect: Fit (Contain)' : next === 'cover' ? 'Aspect: Crop (Cover)' : 'Aspect: Stretch (Fill)');
      // mpv renders outside the WebView, so CSS object-fit cannot reach it. Its
      // equivalent of "Cover" is panscan, which crops the letterbox overflow.
      // Media3 exposes no aspect API, so there the button stays cosmetic.
      if (nativeActive && playerEngine === 'mpv') {
        mpvEngine.setPanscan(next === 'cover' ? 1 : 0).catch(() => undefined);
      }
      return next;
    });
  }, [flash, nativeActive, playerEngine]);

  const theme = getTheme(settings.theme);
  const themeVars = useMemo(() => theme.vars as React.CSSProperties, [theme]);

  const wakeControls = useCallback(() => {
    setControlsVisible(true);
    if (hideTimer.current) window.clearTimeout(hideTimer.current);
    if (settings.oscTimeout > 0) {
      hideTimer.current = window.setTimeout(() => {
        if (!menu) setControlsVisible(false);
      }, settings.oscTimeout);
    }
  }, [settings.oscTimeout, menu]);

  useEffect(() => {
    wakeControls();
    return () => { if (hideTimer.current) window.clearTimeout(hideTimer.current); };
  }, [wakeControls]);

  useEffect(() => {
    if (menu) setControlsVisible(true);
  }, [menu]);

  // While a native engine draws the picture, the WebView must be transparent so
  // mpv's SurfaceView shows through. The class is what the CSS keys off.
  useEffect(() => {
    if (!nativeActive) return;
    document.documentElement.classList.add('player-vlc-active');
    document.body.classList.add('player-vlc-active');
    document.getElementById('root')?.classList.add('player-vlc-active');
    return () => {
      document.documentElement.classList.remove('player-vlc-active');
      document.body.classList.remove('player-vlc-active');
      document.getElementById('root')?.classList.remove('player-vlc-active');
    };
  }, [nativeActive]);

  useEffect(() => {
    if (isAndroidApp()) {
      setImmersiveFullscreen(true, settings.landscapeLock);
    }
    return () => {
      if (isAndroidApp()) {
        setImmersiveFullscreen(false, false);
      }
    };
  }, [settings.landscapeLock]);

  useEffect(() => {
    const onChange = () => {
      const full = Boolean(document.fullscreenElement);
      setIsFullscreen(full);
      if (!full) setImmersiveFullscreen(false, settings.landscapeLock);
    };
    document.addEventListener('fullscreenchange', onChange);
    return () => {
      document.removeEventListener('fullscreenchange', onChange);
      setImmersiveFullscreen(false, false);
    };
  }, [settings.landscapeLock]);

  const seek = useCallback((seconds: number, label?: string) => {
    engine.seekBy(seconds);
    flash(label ?? `${seconds > 0 ? '+' : ''}${Math.round(seconds)}s`);
    wakeControls();
  }, [engine, flash, wakeControls]);

  const changeVolume = useCallback((percent: number, showOsd = true) => {
    engine.setVolume(percent);
    if (showOsd) flash(`Volume ${clamp(Math.round(percent), 0, 100)}%`);
  }, [engine, flash]);

  const changeSpeed = useCallback((next: number) => {
    engine.setSpeed(next);
    flash(`Speed ${formatSpeed(clamp(Number(next.toFixed(2)), 0.25, 4))}`);
  }, [engine, flash]);

  const shiftSubtitleDelay = useCallback((delta: number) => {
    const next = clamp(Number(((settings.subtitleOffset || 0) + delta).toFixed(2)), -10, 10);
    onSettingsChange({ subtitleOffset: next });
    flash(`Sub delay ${next > 0 ? '+' : ''}${next}s`);
  }, [settings.subtitleOffset, onSettingsChange, flash]);

  const jumpRatio = useCallback((ratio: number) => {
    if (!duration) return;
    engine.seekTo(duration * ratio);
    flash(formatTime(duration * ratio));
  }, [duration, engine, flash]);

  /** Keyboard map, mirroring mpv bindings + Z/X subtitle sync & N next episode. */
  const keyboardStateRef = useRef({
    engine,
    flash,
    jumpRatio,
    loop,
    menu,
    muted,
    currentText,
    textTracks,
    onRequestClose,
    onNextEpisode,
    playing,
    rate,
    settings,
    onSettingsChange,
    changeSpeed,
    changeVolume,
    shiftSubtitleDelay,
    seek,
    volume,
    wakeControls,
    audioSubDialogOpen,
    setAudioSubDialogOpen,
    setMenu,
    setStatsOpen,
  });
  keyboardStateRef.current = {
    engine,
    flash,
    jumpRatio,
    loop,
    menu,
    muted,
    currentText,
    textTracks,
    onRequestClose,
    onNextEpisode,
    playing,
    rate,
    settings,
    onSettingsChange,
    changeSpeed,
    changeVolume,
    shiftSubtitleDelay,
    seek,
    volume,
    wakeControls,
    audioSubDialogOpen,
    setAudioSubDialogOpen,
    setMenu,
    setStatsOpen,
  };

  useEffect(() => {
    const handler = (event: KeyboardEvent) => {
      const state = keyboardStateRef.current;
      const target = event.target as HTMLElement | null;
      if (target && ['INPUT', 'SELECT', 'TEXTAREA'].includes(target.tagName)) return;
      const key = event.key;
      const step = state.settings.seekStep;

      if (key === 'Escape') {
        if (state.audioSubDialogOpen) { state.setAudioSubDialogOpen(false); return; }
        if (state.menu) { state.setMenu(null); return; }
        if (document.fullscreenElement) { document.exitFullscreen().catch(() => undefined); return; }
        state.onRequestClose();
        return;
      }
      if (key === ' ' || key.toLowerCase() === 'k') {
        event.preventDefault();
        state.engine.toggle();
        state.flash(state.playing ? 'Pause' : 'Play');
        return;
      }
      switch (key) {
        case 'ArrowLeft': state.seek(event.shiftKey ? -60 : -step); break;
        case 'ArrowRight': state.seek(event.shiftKey ? 60 : step); break;
        case 'ArrowUp': event.preventDefault(); state.changeVolume(state.volume + 5); break;
        case 'ArrowDown': event.preventDefault(); state.changeVolume(state.volume - 5); break;
        case 'n': case 'N': if (state.onNextEpisode) state.onNextEpisode(); break;
        case ',': state.engine.stepFrame(-1); state.flash('Frame −'); break;
        case '.': state.engine.stepFrame(1); state.flash('Frame +'); break;
        case '[': state.changeSpeed(state.rate - 0.1); break;
        case ']': state.changeSpeed(state.rate + 0.1); break;
        case '{': state.changeSpeed(state.rate / 2); break;
        case '}': state.changeSpeed(state.rate * 2); break;
        case 'Backspace': state.changeSpeed(1); break;
        case 'm': case 'M': state.engine.toggleMute(); state.flash(state.muted ? 'Unmute' : 'Mute'); break;
        case 'j': case 'J': state.engine.cycleText(key === 'J' ? -1 : 1); state.flash('Subtitle track'); break;
        case 'z': case 'Z': state.shiftSubtitleDelay(-0.25); break;
        case 'x': case 'X': state.shiftSubtitleDelay(0.25); break;
        case '#': state.engine.cycleAudio(); state.flash('Audio track'); break;
        case 'c': case 'C':
          state.engine.selectText(state.currentText ? '' : (state.textTracks[0]?.id || ''));
          state.flash(state.currentText ? 'Subtitles off' : 'Subtitles on');
          break;
        case 'q': case 'Q': state.onSettingsChange({ subtitleSize: clamp(state.settings.subtitleSize - 10, 50, 300) }); state.flash('Subtitles smaller'); break;
        case 'w': case 'W': state.onSettingsChange({ subtitleSize: clamp(state.settings.subtitleSize + 10, 50, 300) }); state.flash('Subtitles larger'); break;
        case 'f': case 'F': state.engine.toggleFullscreen(); break;
        case 'p': case 'P': state.engine.togglePip(); break;
        case 'i': case 'I': state.setStatsOpen((open) => !open); break;
        case 'l': case 'L': state.engine.toggleLoop(); state.flash(state.loop.b !== null ? 'Loop cleared' : state.loop.a !== null ? 'Loop B set' : 'Loop A set'); break;
        case 's': case 'S': state.engine.saveFrame(); break;
        case '?': case 'h': case 'H': state.setMenu((current) => (current === 'help' ? null : 'help')); break;
        default:
          if (/^[0-9]$/.test(key)) state.jumpRatio(Number(key) * 10);
      }
      state.wakeControls();
    };
    window.addEventListener('keydown', handler);
    return () => window.removeEventListener('keydown', handler);
  }, []);

  // Android's hardware back is a separate event from Escape, and without a
  // handler here it reached App's chain and closed the whole player — skipping
  // the audio dialog, the menu and fullscreen. Same layering, same order.
  useEffect(() => {
    const onHardwareBack = (event: Event) => {
      const state = keyboardStateRef.current;
      event.preventDefault();
      event.stopPropagation();
      if (state.audioSubDialogOpen) { state.setAudioSubDialogOpen(false); return; }
      if (state.menu) { state.setMenu(null); return; }
      if (document.fullscreenElement) { document.exitFullscreen().catch(() => undefined); return; }
      state.onRequestClose();
    };
    window.addEventListener('praha:hardware-back', onHardwareBack, true);
    return () => window.removeEventListener('praha:hardware-back', onHardwareBack, true);
  }, []);

  const ratioFromEvent = (clientX: number) => {
    const bar = seekRef.current;
    if (!bar) return 0;
    const rect = bar.getBoundingClientRect();
    return clamp((clientX - rect.left) / rect.width, 0, 1);
  };

  const onScrubMove = (event: React.PointerEvent) => {
    if (!duration) return;
    const ratio = ratioFromEvent(event.clientX);
    setScrub({ ratio, seconds: ratio * duration });
    if (event.buttons === 1) { engine.seekTo(ratio * duration); wakeControls(); }
  };

  const onScrubCommit = (event: React.PointerEvent) => {
    if (!duration) return;
    engine.seekTo(ratioFromEvent(event.clientX) * duration);
    setScrub(null);
    wakeControls();
  };

  const zoneOf = (clientX: number): 'left' | 'center' | 'right' => {
    const stage = stageRef.current;
    if (!stage) return 'center';
    const rect = stage.getBoundingClientRect();
    const ratio = (clientX - rect.left) / rect.width;
    return ratio < 0.33 ? 'left' : ratio > 0.67 ? 'right' : 'center';
  };

  const showRipple = (side: 'left' | 'right', label: string) => {
    setRipple({ id: Date.now(), side, label });
    window.setTimeout(() => setRipple(null), 600);
  };

  const onTouchStart = (event: React.TouchEvent) => {
    if (!settings.gestures || event.touches.length !== 1 || (event.target instanceof Element && event.target.closest('button, input, select, a, .mpv-seek, .mpv-menu, .mpv-help, [role=slider]'))) { gestureRef.current = null; tapRef.current = null; return; }
    const touch = event.touches[0];
    const zone = zoneOf(touch.clientX);
    tapRef.current = { time: Date.now(), zone };
    gestureRef.current = { x: touch.clientX, y: touch.clientY, mode: 'none', base: 0 };
    longPressTimer.current = window.setTimeout(() => {
      if (gestureRef.current && gestureRef.current.mode === 'none' && playing) {
        speedBoostRef.current = rate;
        engine.setSpeed(2);
        flash('Speed 2x (hold)');
      }
    }, 500);
  };

  const onTouchMove = (event: React.TouchEvent) => {
    if (!settings.gestures || !gestureRef.current || event.touches.length !== 1) return;
    const touch = event.touches[0];
    const gesture = gestureRef.current;
    const deltaX = touch.clientX - gesture.x;
    const deltaY = touch.clientY - gesture.y;

    if (gesture.mode === 'none') {
      if (Math.abs(deltaX) > 24 && Math.abs(deltaX) > Math.abs(deltaY)) {
        gesture.mode = 'seek';
        // Capture the start position once: seekTo() updates currentTime on
        // every move, so adding an absolute delta to the live value compounds.
        gesture.base = currentTime;
      }
      else if (Math.abs(deltaY) > 24) {
        gesture.mode = zoneOf(gesture.x) === 'left' ? 'brightness' : 'volume';
        gesture.base = gesture.mode === 'volume' ? volume : settings.brightness;
      } else return;
      if (longPressTimer.current) window.clearTimeout(longPressTimer.current);
    }

    if (gesture.mode === 'seek' && duration) {
      // Duration-scaled sweep (port of Nuvio): short content needs precision,
      // long content needs reach — a full-width drag covers 60/90/120s.
      const sweep = duration < 1800 ? 60 : duration < 3600 ? 90 : 120;
      const delta = (deltaX / 320) * sweep;
      engine.seekTo(clamp(gesture.base + delta, 0, duration));
      setGestureLabel(`${delta > 0 ? '+' : '−'}${formatTime(Math.abs(delta))}`);
    } else if (gesture.mode === 'volume') {
      const next = clamp(gesture.base - (deltaY / 220) * 100, 0, 100);
      engine.setVolume(next);
      setGestureLabel(`Volume ${Math.round(next)}%`);
      setGestureHud({ mode: 'volume', level: Math.round(next), fill: Math.round(next) });
    } else if (gesture.mode === 'brightness') {
      const next = clamp(gesture.base - (deltaY / 220) * 100, 20, 150);
      onSettingsChange({ brightness: next });
      setGestureLabel(`Brightness ${Math.round(next)}%`);
      setGestureHud({
        mode: 'brightness',
        level: Math.round(next),
        fill: Math.round(((next - 20) / 130) * 100),
      });
    }
  };

  const onTouchEnd = () => {
    if (longPressTimer.current) window.clearTimeout(longPressTimer.current);
    if (speedBoostRef.current !== null) {
      engine.setSpeed(speedBoostRef.current);
      speedBoostRef.current = null;
      flash(`Speed ${formatSpeed(rate)}`);
    }
    const gesture = gestureRef.current;
    gestureRef.current = null;
    setGestureLabel('');
    setGestureHud(null);
    if (gesture && gesture.mode !== 'none') { wakeControls(); return; }

    const tap = tapRef.current;
    tapRef.current = null;
    if (!tap || !settings.gestures) return;
    const previousTap = lastTapRef.current;
    const isDoubleTap = Boolean(previousTap && previousTap.zone === tap.zone && tap.time - previousTap.time < 300);
    lastTapRef.current = isDoubleTap ? null : tap;
    if (tap.zone === 'center') {
      // The help card promises double-tap center → play/pause; a single tap
      // only brings the controls back.
      if (isDoubleTap) {
        engine.toggle();
        flash(engine.playing ? 'Pause' : 'Play');
      } else wakeControls();
      return;
    }
    if (!isDoubleTap) { wakeControls(); return; }
    // Accumulating double-tap seek (port of Nuvio): rapid taps chain
    // 10s → 20s → 30s… each tap applies one step from the current position
    // while the ripple shows the chained total; a >800ms gap restarts.
    const now = Date.now();
    const previousChain = seekChainRef.current;
    const chained = previousChain && previousChain.side === tap.zone && now - previousChain.last < 800;
    const accumulated = (chained ? previousChain.amount : 0) + settings.seekStep;
    seekChainRef.current = { side: tap.zone, amount: accumulated, last: now };
    const delta = tap.zone === 'left' ? -settings.seekStep : settings.seekStep;
    engine.seekBy(delta);
    showRipple(tap.zone === 'left' ? 'left' : 'right', `${delta > 0 ? '+' : '−'}${accumulated}s`);
  };

  const onUploadSubtitles = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file) return;
    try {
      const parsed = await parseLocalSubtitleFile(file);
      setLocalSubs((current) => [parsed, ...current]);
      flash(`Loaded ${file.name}`);
    } catch {
      flash('Could not parse subtitle file');
    }
  };

  const activeIntroSegment = useMemo(() => {
    if (!settings.skipIntro) return null;
    return introSegments.find((seg) => currentTime >= seg.start && currentTime < seg.end - 1) || null;
  }, [introSegments, currentTime, settings.skipIntro]);

  const showUpNext = Boolean(
    settings.autoNextEpisode &&
    onNextEpisode &&
    nextEpisodeLabel &&
    !upNextDismissed &&
    duration > 180 &&
    duration - currentTime <= 28 &&
    duration - currentTime > 0,
  );

  // Preload the next episode's sources as soon as the up-next window opens
  // (port of Nuvio's preload lead) so tapping Play Next is instant.
  const preloadFiredRef = useRef<string | null>(null);
  useEffect(() => {
    if (!showUpNext || !onPreloadNextEpisode) return;
    const key = `${media?.id || ''}:${duration.toFixed(0)}`;
    if (preloadFiredRef.current === key) return;
    preloadFiredRef.current = key;
    onPreloadNextEpisode();
  }, [showUpNext, onPreloadNextEpisode, media?.id, duration]);

  useEffect(() => {
    if (!fatal || !onFindSources) return;
    const key = `${media?.id || ''}:${stream.id || ''}`;
    if (autoRecoveredRef.current === key) return;
    const timer = window.setTimeout(() => {
      autoRecoveredRef.current = key;
      onFindSources(true);
    }, 2500);
    return () => window.clearTimeout(timer);
  }, [fatal, onFindSources, media?.id, stream.id]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video || nativeActive) { setAudioOnly(false); return; }
    const check = () => setAudioOnly(Boolean(playing) && (video.videoWidth || 0) === 0);
    check();
    video.addEventListener('loadedmetadata', check);
    video.addEventListener('resize', check);
    const id = window.setInterval(check, 1000);
    return () => {
      video.removeEventListener('loadedmetadata', check);
      video.removeEventListener('resize', check);
      window.clearInterval(id);
    };
  }, [playing, media?.id, nativeActive]);

  const progressRatio = duration ? currentTime / duration : 0;
  const bufferedRatio = duration ? buffered / duration : 0;
  const activeLevelLabel = currentLevel === -1
    ? `Auto${levels.length && stats?.bitrate ? ` · ${formatBitrate(stats.bitrate)}` : ''}`
    : (levels.find((level) => level.id === currentLevel)?.label || 'Custom');
  const activeSubtitle = textTracks.find((track) => track.id === currentText);
  const activeAudio = audioTracks.find((track) => track.id === currentAudio);


  return (
    <div
      ref={stageRef}
      className={`mpv-stage ${controlsVisible ? 'controls-on' : 'controls-off'} ${waiting ? 'is-buffering' : ''}`}
      style={{
        ...themeVars,
        background: nativeActive ? 'transparent' : '#000',
      }}
      onMouseMove={wakeControls}
      onMouseLeave={() => { if (!menu && settings.oscTimeout > 0) setControlsVisible(false); }}
      onTouchStart={onTouchStart}
      onTouchMove={onTouchMove}
      onTouchEnd={onTouchEnd}
      // The OS cancels a touch (a notification shade pull, a system gesture)
      // without a touchend; without this the 2x-hold speed boost and the
      // gesture HUD stayed stuck after that.
      onTouchCancel={onTouchEnd}
    >
      <input
        ref={fileInputRef}
        type="file"
        accept=".srt,.vtt,.ass,.ssa,text/vtt,application/x-subrip"
        hidden
        onChange={onUploadSubtitles}
      />

      <video
        ref={videoRef}
        playsInline
        style={{
          filter: settings.brightness === 100 ? undefined : `brightness(${settings.brightness}%)`,
          objectFit: aspectFit,
          opacity: nativeActive ? 0 : 1,
          pointerEvents: nativeActive ? 'none' : 'auto',
          background: nativeActive ? 'transparent' : '#000',
        }}
        onError={(event) => {
          const element = event.currentTarget;
          const error = element.error;
          // The `nativeActive` prop is not a reliable gate here: it flips after
          // the attach effect runs, so a real failure could land while it was
          // still false-but-stale, and it is the native path that *clears* the
          // element's src. Key off the element instead — no attached source
          // means there was nothing to fail, which is exactly the native case.
          const attached = Boolean(element.currentSrc || element.getAttribute('src'));
          if (error && attached) setFatal(mediaErrorMessage(error.code, stream.url, stream.format));
        }}
      >
        {preparedSubtitles.map((subtitle, index) => (
          <track
            key={`${subtitle.id || subtitle.name || index}`}
            kind="subtitles"
            src={subtitle.url}
            label={subtitle.name || subtitle.language}
            srcLang={(subtitle.language || 'und').slice(0, 2).toLowerCase()}
            default={index === 0}
          />
        ))}
      </video>

      {audioOnly && (
        <div className="mpv-audio-only" aria-hidden="true">
          {media?.poster ? <img src={media.poster} alt="" /> : <AudioLines size={48} />}
          <span>Audio only</span>
        </div>
      )}

      {/* PlayTorrio-style Top Overlay HUD Bar */}
      <div className={`mpv-top-bar ${controlsVisible ? 'visible' : ''}`} onClick={(e) => e.stopPropagation()}>
        <div className="mpv-top-left">
          <div className="playtorrio-top-meta">
            <span className="playtorrio-top-tag">NOW PLAYING</span>
            <h2 className="playtorrio-top-title">{displayTitle}</h2>
          </div>
        </div>

        <div className="mpv-top-right">
          <span className="playtorrio-top-source">
            {(stream.sourceType || 'STREMIO').toUpperCase()} · {stream.sourceName || 'Stream'}
          </span>
          {onNextEpisode && nextEpisodeLabel && (
            <button className="mpv-chip mpv-next-btn" onClick={onNextEpisode} disabled={nextEpisodeLoading} title={`Next: ${nextEpisodeLabel}`}>
              <FastForward size={14} /> <span>{nextEpisodeLoading ? 'Finding…' : nextEpisodeLabel}</span>
            </button>
          )}
          <button className="playtorrio-top-close" onClick={onRequestClose} aria-label="Exit player" title="Close player">
            <X size={20} />
          </button>
        </div>
      </div>

      <style>{`
        .mpv-stage video::cue {
          font-size: ${settings.subtitleSize}%;
          color: ${settings.subtitleColor};
          background: ${settings.subtitleBgOpacity === 0 ? 'transparent' : `rgba(0,0,0,${((settings.subtitleBgOpacity ?? 55) / 100).toFixed(2)})`};
          text-shadow: ${
            settings.subtitleOutline === 'none'
              ? 'none'
              : settings.subtitleOutline === 'thin'
              ? '1px 1px 1px #000, -1px -1px 1px #000, 1px -1px 1px #000, -1px 1px 1px #000'
              : settings.subtitleOutline === 'thick'
              ? '0 0 6px #000, 2px 2px 0 #000, -2px -2px 0 #000, 2px -2px 0 #000, -2px 2px 0 #000'
              : settings.subtitleOutline === 'shadow'
              ? '2px 2px 4px rgba(0,0,0,0.9)'
              : '0 0 4px #000, 0 0 2px #000, 2px 2px 2px #000'
          };
          ${settings.subtitlePosition === 'top' ? 'line: 10%;' : settings.subtitlePosition === 'middle' ? 'line: 50%;' : ''}
        }
      `}</style>

      {waiting && <div className="mpv-spinner" aria-hidden="true"><span /></div>}

      <button className="mpv-center-toggle" onClick={() => { engine.toggle(); flash(playing ? 'Pause' : 'Play'); }} aria-label={playing ? 'Pause' : 'Play'}>
        {playing ? <Pause size={30} /> : <Play size={30} fill="currentColor" />}
      </button>

      {resumeBanner && initialTime > 5 && (
        <div className="mpv-floating-pill mpv-resume-pill" onClick={(e) => e.stopPropagation()}>
          <span>Resumed at <strong>{formatTime(initialTime)}</strong></span>
          <button onClick={() => { engine.seekTo(0); setResumeBanner(false); flash('Restarted'); }}>
            <RotateCcw size={13} /> Start over
          </button>
        </div>
      )}

      {activeIntroSegment && (
        <button
          className="mpv-floating-pill mpv-skip-intro"
          onClick={(e) => {
            e.stopPropagation();
            engine.seekTo(activeIntroSegment.end);
            flash('Skipped intro');
          }}
        >
          <FastForward size={15} /> {activeIntroSegment.label}
        </button>
      )}

      {showUpNext && onNextEpisode && (
        <div className="mpv-floating-pill mpv-upnext-card" onClick={(e) => e.stopPropagation()}>
          <div>
            <small>UP NEXT IN {Math.max(1, Math.ceil(duration - currentTime))}s</small>
            <strong>{nextEpisodeLabel}</strong>
          </div>
          <button className="mpv-upnext-play" onClick={onNextEpisode}>
            <Play size={14} fill="currentColor" /> Play now
          </button>
          <button className="mpv-upnext-dismiss" onClick={() => setUpNextDismissed(true)} aria-label="Dismiss Up Next">
            <X size={13} />
          </button>
        </div>
      )}

      {gestureHud && (
        <div className={`mpv-gesture-bar-container ${gestureHud.mode === 'brightness' ? 'left' : 'right'}`}>
          <span className="mpv-gesture-bar-label">{gestureHud.level}%</span>
          <div className="mpv-gesture-bar-track">
            <div className="mpv-gesture-bar-fill" style={{ height: `${gestureHud.fill}%` }} />
          </div>
        </div>
      )}
      {ripple && <div className={`mpv-ripple ${ripple.side}`}><b>{ripple.label}</b></div>}
      {gestureLabel && <div className="mpv-gesture-label">{gestureLabel}</div>}
      {osd && <div className="mpv-osd" role="status">{osd}</div>}
      {engine.recoveryStatus && !fatal && <div className="mpv-recovery-status" role="status">{engine.recoveryStatus}</div>}

      {/* Engine chip: answers "what is playing this?" at the exact moment users
          ask it — while connecting, buffering, or recovering. Hidden once
          playback is smooth so it never becomes chrome clutter. */}
      {!fatal && (!playing || waiting || engine.recoveryStatus) && (
        <div className="mpv-engine-chip" role="status">
          <Activity size={11} />
          <span>{engine.engineLabel}</span>
          {waiting && <em>buffering</em>}
        </div>
      )}

      {statsOpen && stats && (
        <div className="mpv-stats">
          <h4><Activity size={13} /> Statistics</h4>
          <dl>
            <div><dt>Engine</dt><dd>{stats.engineName}</dd></div>
            <div><dt>State</dt><dd>{fatal ? 'Error' : waiting ? 'Buffering' : playing ? 'Playing' : 'Paused / loading'}</dd></div>
            <div><dt>Network</dt><dd>{typeof navigator !== 'undefined' && !navigator.onLine ? 'Offline' : 'Online (device)'}</dd></div>
            <div><dt>Recovery</dt><dd>{engine.recoveryAttempts}/{MAX_STALL_RETRIES} attempts</dd></div>
            <div><dt>Video</dt><dd>{stats.width && stats.height ? `${stats.width}×${stats.height}` : '—'}</dd></div>
            <div><dt>FPS</dt><dd>{stats.fps ? `${stats.fps}` : '—'}</dd></div>
            <div><dt>Frames</dt><dd>{stats.totalFrames} total · {stats.droppedFrames} dropped</dd></div>
            <div><dt>Quality</dt><dd>{activeLevelLabel}</dd></div>
            <div><dt>Bitrate</dt><dd>{formatBitrate(stats.bitrate)}</dd></div>
            <div><dt>Buffer</dt><dd>{formatTime(stats.buffered)} ahead</dd></div>
            <div>
              <dt>P2P</dt>
              <dd>{stats.p2p.enabled
                ? `${stats.p2p.peers} peers · ${formatBytes(stats.p2p.fromPeersBytes)} peers / ${formatBytes(stats.p2p.fromHttpBytes)} HTTP`
                : 'off'}</dd>
            </div>
            {stats.p2p.enabled && stats.p2p.errors > 0 && <div><dt>P2P errors</dt><dd>{stats.p2p.errors}</dd></div>}
            <div><dt>Host</dt><dd>{streamHost(stream.url)}</dd></div>
            <div><dt>Subtitles</dt><dd>{activeSubtitle ? activeSubtitle.label : 'off'}{settings.subtitleOffset ? ` (${settings.subtitleOffset > 0 ? '+' : ''}${settings.subtitleOffset}s)` : ''}</dd></div>
            <div><dt>Audio</dt><dd>{activeAudio ? activeAudio.label : 'default'}{muted ? ' (muted)' : ''}</dd></div>
            <div><dt>Speed</dt><dd>{formatSpeed(rate)}</dd></div>
          </dl>
        </div>
      )}

      {menu === 'help' && (
        <div className="mpv-help" role="dialog" aria-label="Keyboard shortcuts" onClick={(event) => event.stopPropagation()}>
          <header><span><Keyboard size={15} /> Keyboard & gestures</span><button onClick={() => setMenu(null)} aria-label="Close help"><X size={15} /></button></header>
          <div className="mpv-help-body">
            {SHORTCUT_GROUPS.map((group) => (
              <section key={group}>
                <h5>{group}</h5>
                {SHORTCUTS.filter((shortcut) => shortcut.group === group).map((shortcut) => (
                  <div key={shortcut.action}><span>{shortcut.action}</span><kbd>{shortcut.keys.join(' + ')}</kbd></div>
                ))}
              </section>
            ))}
            <section>
              <h5>Touch gestures</h5>
              <div><span>Double-tap left / right</span><kbd>seek {settings.seekStep}s</kbd></div>
              <div><span>Double-tap center</span><kbd>play / pause</kbd></div>
              <div><span>Swipe horizontally</span><kbd>seek</kbd></div>
              <div><span>Swipe up/down (right side)</span><kbd>volume</kbd></div>
              <div><span>Swipe up/down (left side)</span><kbd>brightness</kbd></div>
              <div><span>Long press while playing</span><kbd>2x speed</kbd></div>
            </section>
          </div>
        </div>
      )}

      {fatal && (
        <div className="mpv-fatal">
          <CircleX size={26} />
          <h3>Playback unavailable</h3>
          <p>{fatal}</p>
          <button className="mpv-chip" onClick={() => { setFatal(''); engine.retry(); }}>Try again</button>
          {onTryAnother && <button className="mpv-chip" onClick={onTryAnother}>Try another source</button>}
          {onFindSources && <button className="mpv-chip" onClick={() => onFindSources()}>Find sources</button>}
        </div>
      )}

      <div className="playtorrio-bottom-bar" onClick={(event) => event.stopPropagation()}>
        <div className="playtorrio-progress-row">
          <span className="playtorrio-time-label">{formatTime(currentTime)}</span>
          <div
            ref={seekRef}
            className="mpv-seek"
            role="slider"
            aria-label="Seek"
            aria-valuemin={0}
            aria-valuemax={Math.round(duration)}
            aria-valuenow={Math.round(currentTime)}
            tabIndex={0}
            onPointerMove={onScrubMove}
            onPointerLeave={() => setScrub(null)}
            onPointerDown={(event) => { event.currentTarget.setPointerCapture(event.pointerId); onScrubCommit(event); }}
          >
            <div className="mpv-seek-track">
              <span className="buffered" style={{ width: `${bufferedRatio * 100}%` }} />
              {/* Skip segments (intro/recap/credits) painted on the timeline —
                  port of PlayTorrio's colored scrubber markers. */}
              {duration > 0 && introSegments.map((seg, index) => (
                <span
                  key={`${seg.start}-${index}`}
                  className="mpv-seek-skipseg"
                  style={{ left: `${Math.min(100, (seg.start / duration) * 100)}%`, width: `${Math.min(100, ((seg.end - seg.start) / duration) * 100)}%` }}
                />
              ))}
              {duration > 0 && marks.map((mark) => (
                <span
                  key={`${mark.start}`}
                  className="mpv-seek-chapter"
                  style={{ left: `${mark.percent}%` }}
                  title={`${mark.title} · ${formatTime(mark.start)}`}
                />
              ))}
              <span className="played" style={{ width: `${progressRatio * 100}%` }} />
            </div>
            <span className="mpv-seek-handle" style={{ left: `${progressRatio * 100}%` }} />
            {scrub && <span className="mpv-seek-preview" style={{ left: `${scrub.ratio * 100}%` }}>{formatTime(scrub.seconds)}</span>}
            {loop.a !== null && duration > 0 && <span className="mpv-loop-a" style={{ left: `${(loop.a / duration) * 100}%` }} />}
            {loop.b !== null && duration > 0 && <span className="mpv-loop-b" style={{ left: `${(loop.b / duration) * 100}%` }} />}
          </div>
          <span className="playtorrio-time-label right">
            {duration > 0 ? `-${formatTime(Math.max(0, duration - currentTime))}` : formatTime(0)}
          </span>
          {duration > 0 && duration - currentTime > 30 && (
            <button
              className="mpv-live-pill"
              onClick={() => { engine.seekTo(duration); setOsd('Jumped to live edge'); }}
              title="Jump to live edge"
            >
              ● LIVE
            </button>
          )}
        </div>

        <div className="playtorrio-controls-row">
          {/* Left Playback Group (PlayTorrio style) */}
          <div className="playtorrio-left-group">
            <button
              className="playtorrio-btn-play"
              onClick={engine.toggle}
              aria-label={playing ? 'Pause' : 'Play'}
              title={playing ? 'Pause' : 'Play'}
            >
              {playing ? <Pause size={28} /> : <Play size={28} fill="currentColor" />}
            </button>

            <button
              className="playtorrio-btn-icon"
              onClick={() => seek(-settings.seekStep, `-${settings.seekStep}s`)}
              aria-label={`Back ${settings.seekStep} seconds`}
              title="Replay"
            >
              <RotateCcw size={20} />
              <span className="badge-10">{settings.seekStep}</span>
            </button>

            <button
              className="playtorrio-btn-icon"
              onClick={() => seek(settings.seekStep, `+${settings.seekStep}s`)}
              aria-label={`Forward ${settings.seekStep} seconds`}
              title="Forward"
            >
              <RotateCcw size={20} style={{ transform: 'scaleX(-1)' }} />
              <span className="badge-10">{settings.seekStep}</span>
            </button>

            {media?.type === 'series' && (
              <button
                className="playtorrio-btn-chip"
                onClick={() => seek(85, '+85s Intro')}
                title="Skip 85s Opening"
              >
                <FastForward size={14} />
                <span>+85s Intro</span>
              </button>
            )}
          </div>

          {/* Right Action Group (PlayTorrio 4 buttons: Aspect, Subs, Audio, Settings) */}
          <div className="playtorrio-right-group">
            <button
              className="playtorrio-btn-icon"
              onClick={toggleAspectFit}
              aria-label="Aspect Ratio"
              title={`Aspect: ${aspectFit}`}
            >
              <Maximize size={20} />
              <span className="btn-label">{aspectFit === 'contain' ? 'Fit' : aspectFit === 'cover' ? 'Zoom' : 'Fill'}</span>
            </button>

            <button
              className={`playtorrio-btn-icon ${audioSubDialogOpen && audioSubDialogTab === 'subs' ? 'active' : ''}`}
              onClick={() => {
                if (isAndroidApp() || (typeof window !== 'undefined' && window.innerWidth <= 768)) {
                  setAudioSubDialogTab('subs');
                  setAudioSubDialogOpen(true);
                } else {
                  setMenu(menu === 'subs' ? null : 'subs');
                }
              }}
              aria-label="Subtitles"
              title="Subtitles"
            >
              <Captions size={20} />
              <span className="btn-label">{currentText ? 'Subs' : 'Off'}</span>
            </button>

            <button
              className={`playtorrio-btn-icon ${audioSubDialogOpen && audioSubDialogTab === 'audio' ? 'active' : ''}`}
              onClick={() => {
                if (isAndroidApp() || (typeof window !== 'undefined' && window.innerWidth <= 768)) {
                  setAudioSubDialogTab('audio');
                  setAudioSubDialogOpen(true);
                } else {
                  setMenu(menu === 'audio' ? null : 'audio');
                }
              }}
              aria-label="Audio tracks"
              title="Audio & Volume"
            >
              <Volume2 size={20} />
              <span className="btn-label">Audio</span>
            </button>

            <button
              className={`playtorrio-btn-icon ${menu === 'settings' ? 'active' : ''}`}
              onClick={() => setMenu(menu === 'settings' ? null : 'settings')}
              aria-label="Settings"
              title="Settings"
            >
              <Settings2 size={20} />
              <span className="btn-label">Settings</span>
            </button>
          </div>
        </div>

        {/* PlayTorrio Footer Row with Stream Info and External Players */}
        <div className="playtorrio-footer-row">
          <div className="playtorrio-footer-info">
            <span className="playtorrio-footer-title">
              {stream.title || stream.sourceName || displayTitle}
            </span>
            <span className="playtorrio-footer-details">
              {(stream.provider || stream.sourceName || 'Direct Stream') + (stream.quality ? ` · ${stream.quality}` : '')}
            </span>
          </div>

          <div className="playtorrio-ext-player-group">
            <button
              className="playtorrio-ext-btn"
              onClick={() => openExternalPlayer(stream, displayTitle, 'vlc')}
              title="Open in VLC"
            >
              <Smartphone size={13} /> VLC
            </button>
            <button
              className="playtorrio-ext-btn"
              onClick={() => openExternalPlayer(stream, displayTitle, 'mpv')}
              title="Open in mpv"
            >
              mpv
            </button>
            {isAndroidApp() && (
              <button
                className="playtorrio-ext-btn"
                onClick={() => openExternalPlayer(stream, displayTitle, 'mx')}
                title="Open in MX Player"
              >
                MX
              </button>
            )}
            <button
              className="playtorrio-ext-btn"
              onClick={() => openExternalPlayer(stream, displayTitle, 'chooser')}
              title="Open in external player"
            >
              External <ExternalLink size={12} />
            </button>
          </div>

          <div className="playtorrio-footer-right">
            <span className="playtorrio-footer-engine">mpvRx player</span>
            <button
              className="playtorrio-footer-text-btn"
              onClick={() => setMenu(menu === 'help' ? null : 'help')}
            >
              ? shortcuts
            </button>
            <button
              className="playtorrio-footer-icon-btn"
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(stream.url);
                  flash('Stream link copied');
                } catch {
                  flash('Could not copy link');
                }
              }}
              title="Copy stream link"
              aria-label="Copy stream link"
            >
              <Link size={14} />
            </button>
          </div>
        </div>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="speed" title="Playback speed">
          <div className="mpv-list">
            {PLAYBACK_SPEEDS.map((value) => (
              <button key={value} className={Math.abs(rate - value) < 0.01 ? 'active' : ''} onClick={() => { changeSpeed(value); setMenu(null); }}>
                {formatSpeed(value)}{Math.abs(rate - value) < 0.01 && <Check size={14} />}
              </button>
            ))}
          </div>
        </PlayerMenu>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="quality" title="Quality">
          <div className="mpv-list">
            <button className={currentLevel === -1 ? 'active' : ''} onClick={() => { engine.setLevel(-1); setMenu(null); }}>Auto{currentLevel === -1 && <Check size={14} />}</button>
            {[...levels].sort((a, b) => (b.bitrate || 0) - (a.bitrate || 0)).map((level) => (
              <button key={level.id} className={currentLevel === level.id ? 'active' : ''} onClick={() => { engine.setLevel(level.id); setMenu(null); }}>
                {level.label}{level.bitrate ? ` · ${formatBitrate(level.bitrate)}` : ''}{currentLevel === level.id && <Check size={14} />}
              </button>
            ))}
          </div>
        </PlayerMenu>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="audio" title="Audio track">
          <div className="mpv-list">
            {!audioTracks.length && <p className="mpv-track-notice">This device did not expose selectable audio tracks. For MKV or Dolby Digital Plus, try VLC or an AAC source.</p>}
            {isAndroidApp() ? (
              <button onClick={() => openExternalPlayer(stream, media?.title || stream.title, 'vlc')}><AudioLines size={14} /> Open in VLC</button>
            ) : (
              <><p className="mpv-track-notice">Open VLC → Media → Open Network Stream, then paste this link. The link may contain private credentials.</p><button onClick={async () => {
                try { await navigator.clipboard.writeText(stream.url); flash('Stream link copied'); }
                catch { flash('Could not copy stream link'); }
              }}>Copy stream link for VLC</button></>
            )}
            {audioTracks.map((track) => (
              <button key={track.id} className={currentAudio === track.id ? 'active' : ''} onClick={() => { engine.selectAudio(track.id); setMenu(null); }}>
                {track.label}{track.language ? ` (${track.language})` : ''}{currentAudio === track.id && <Check size={14} />}
              </button>
            ))}
          </div>
        </PlayerMenu>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="subs" title="Subtitles">
          <div className="mpv-sub-upload-row">
            <button className="mpv-upload-btn" onClick={() => fileInputRef.current?.click()}>
              <Upload size={13} /> Load .srt / .vtt / .ass file
            </button>
          </div>
          <div className="mpv-list">
            <button className={!currentText ? 'active' : ''} onClick={() => { engine.selectText(''); setMenu(null); }}>Off{!currentText && <Check size={14} />}</button>
            {!textTracks.length && <p className="mpv-track-notice">No subtitles available. Load a subtitle file above or try another source.</p>}
            {textTracks.map((track) => (
              <button key={track.id} className={currentText === track.id ? 'active' : ''} onClick={() => { engine.selectText(track.id); setMenu(null); }}>
                {track.label}{track.language ? ` (${track.language})` : ''}{currentText === track.id && <Check size={14} />}
              </button>
            ))}
          </div>
          <button type="button" className="mpv-upload-btn" onClick={() => setMenu('dub')}>AI Dubbing</button>
          <div className="mpv-menu-extra">
            <div className="mpv-delay-row">
              <span>Sync offset: <strong>{settings.subtitleOffset > 0 ? `+${settings.subtitleOffset}` : settings.subtitleOffset || 0}s</strong></span>
              <div>
                <button onClick={() => shiftSubtitleDelay(-0.25)}>−0.25s</button>
                <button onClick={() => onSettingsChange({ subtitleOffset: 0 })}>0s</button>
                <button onClick={() => shiftSubtitleDelay(0.25)}>+0.25s</button>
              </div>
            </div>
            <label>
              <span>Size {settings.subtitleSize}%</span>
              <input type="range" min={50} max={300} step={10} value={settings.subtitleSize}
                onChange={(event) => onSettingsChange({ subtitleSize: Number(event.target.value) })} />
            </label>
            <label>
              <span>Background opacity {settings.subtitleBgOpacity ?? 55}%</span>
              <input type="range" min={0} max={100} step={5} value={settings.subtitleBgOpacity ?? 55}
                onChange={(event) => onSettingsChange({ subtitleBgOpacity: Number(event.target.value) })} />
            </label>
            <label>
              <span>Color</span>
              <input type="color" value={settings.subtitleColor} onChange={(event) => onSettingsChange({ subtitleColor: event.target.value })} />
            </label>
          </div>
        </PlayerMenu>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="dub" title="AI Dubbing">
          <PlayerDubbing session={effectiveUrl} nativeEngine={engine.nativeEngine} video={videoRef}
            playing={playing && !waiting} rate={rate} baseVolume={muted ? 0 : settings.volume}
            selected={Boolean(currentText)} duck={engine.setDubDuck} />
        </PlayerMenu>

        <PlayerMenu active={menu} close={() => setMenu(null)} id="settings" title="Playback Settings">
          <div className="mpv-menu-extra">
            <div style={{ marginBottom: 12 }}>
              <span style={{ fontSize: 11, fontWeight: 700, color: 'rgba(255,255,255,0.7)', textTransform: 'uppercase' }}>Playback Speed</span>
              <div style={{ display: 'flex', gap: 6, marginTop: 6, flexWrap: 'wrap' }}>
                {PLAYBACK_SPEEDS.map((value) => (
                  <button
                    key={value}
                    style={{
                      flex: '1 0 28%',
                      padding: '6px 0',
                      borderRadius: 8,
                      border: '1px solid rgba(255,255,255,0.12)',
                      background: Math.abs(rate - value) < 0.01 ? 'var(--osc-accent)' : 'rgba(255,255,255,0.06)',
                      color: Math.abs(rate - value) < 0.01 ? '#000' : '#fff',
                      fontWeight: 700,
                      fontSize: 11,
                      cursor: 'pointer',
                    }}
                    onClick={() => changeSpeed(value)}
                  >
                    {formatSpeed(value)}
                  </button>
                ))}
              </div>
            </div>

            <div style={{ marginBottom: 12, borderTop: '1px solid rgba(255,255,255,0.08)', paddingTop: 10 }}>
              <span style={{ fontSize: 11, fontWeight: 700, color: 'rgba(255,255,255,0.7)', textTransform: 'uppercase' }}>External Players</span>
              <div style={{ display: 'flex', gap: 8, marginTop: 6 }}>
                <button
                  className="mpv-chip"
                  style={{ flex: 1, justifyContent: 'center' }}
                  onClick={() => openExternalPlayer(stream, displayTitle, 'vlc')}
                >
                  VLC
                </button>
                <button
                  className="mpv-chip"
                  style={{ flex: 1, justifyContent: 'center' }}
                  onClick={() => openExternalPlayer(stream, displayTitle, 'mpv')}
                >
                  mpv
                </button>
                {isAndroidApp() && (
                  <button
                    className="mpv-chip"
                    style={{ flex: 1, justifyContent: 'center' }}
                    onClick={() => openExternalPlayer(stream, displayTitle, 'mx')}
                  >
                    MX
                  </button>
                )}
              </div>
            </div>

            <label>
              <span><Sun size={13} /> Brightness {Math.round(settings.brightness)}%</span>
              <input type="range" min={20} max={150} step={5} value={settings.brightness}
                onChange={(event) => onSettingsChange({ brightness: Number(event.target.value) })} />
            </label>
            <label>
              <span>Seek step {settings.seekStep}s</span>
              <input type="range" min={5} max={60} step={5} value={settings.seekStep}
                onChange={(event) => onSettingsChange({ seekStep: Number(event.target.value) })} />
            </label>
            <label className="mpv-toggle">
              <span>Auto-play next episode</span>
              <button role="switch" aria-checked={settings.autoNextEpisode} onClick={() => onSettingsChange({ autoNextEpisode: !settings.autoNextEpisode })}>
                {settings.autoNextEpisode ? <Check size={13} /> : null}
              </button>
            </label>
            <label className="mpv-toggle">
              <span>Auto-landscape fullscreen</span>
              <button role="switch" aria-checked={settings.landscapeLock} onClick={() => onSettingsChange({ landscapeLock: !settings.landscapeLock })}>
                {settings.landscapeLock ? <Check size={13} /> : null}
              </button>
            </label>
            <label className="mpv-toggle">
              <span>Skip Intro prompts</span>
              <button role="switch" aria-checked={settings.skipIntro} onClick={() => onSettingsChange({ skipIntro: !settings.skipIntro })}>
                {settings.skipIntro ? <Check size={13} /> : null}
              </button>
            </label>
            <div className="mpv-extras">
              <span className="mpv-extras-title">Subtitles{chapterNow.current ? ` · ${chapterNow.current.title}` : ''}</span>
              <div className="mpv-delay-row">
                <button className="mpv-chip" onClick={() => shiftSubtitle(-1)} aria-label="Subtitles earlier">−</button>
                <span className="mpv-delay-value">{formatSubtitleDelay(subtitleDelay)}</span>
                <button className="mpv-chip" onClick={() => shiftSubtitle(1)} aria-label="Subtitles later">+</button>
                <button
                  className="mpv-chip"
                  onClick={() => { setSubtitleDelay(0); void engine.setSubtitleDelay?.(0); flash('Subtitles 0.0 s'); }}
                  disabled={subtitleDelay === 0}
                >
                  Reset
                </button>
              </div>
              <label>
                <span>Text size {subtitleStyle.fontSize}</span>
                <input
                  type="range"
                  min={SUBTITLE_STYLE_LIMITS.fontSize.min}
                  max={SUBTITLE_STYLE_LIMITS.fontSize.max}
                  step={SUBTITLE_STYLE_LIMITS.fontSize.step}
                  value={subtitleStyle.fontSize}
                  onChange={(event) => applySubtitleStyle({ ...subtitleStyle, fontSize: Number(event.target.value) })}
                />
              </label>
              <label>
                <span>Outline {subtitleStyle.borderSize.toFixed(1)}</span>
                <input
                  type="range"
                  min={SUBTITLE_STYLE_LIMITS.borderSize.min}
                  max={SUBTITLE_STYLE_LIMITS.borderSize.max}
                  step={SUBTITLE_STYLE_LIMITS.borderSize.step}
                  value={subtitleStyle.borderSize}
                  onChange={(event) => applySubtitleStyle({ ...subtitleStyle, borderSize: Number(event.target.value) })}
                />
              </label>
              <label>
                <span>Background {Math.round(subtitleStyle.background * 100)}%</span>
                <input
                  type="range"
                  min={SUBTITLE_STYLE_LIMITS.background.min}
                  max={SUBTITLE_STYLE_LIMITS.background.max}
                  step={SUBTITLE_STYLE_LIMITS.background.step}
                  value={subtitleStyle.background}
                  onChange={(event) => applySubtitleStyle({ ...subtitleStyle, background: Number(event.target.value) })}
                />
              </label>
              <label className="mpv-toggle">
                <span>Bold subtitles</span>
                <button role="switch" aria-checked={subtitleStyle.bold} onClick={() => applySubtitleStyle({ ...subtitleStyle, bold: !subtitleStyle.bold })}>
                  {subtitleStyle.bold ? <Check size={13} /> : null}
                </button>
              </label>
              <label className="mpv-toggle">
                <span>Force style over ASS</span>
                <button role="switch" aria-checked={subtitleStyle.overrideAss} onClick={() => applySubtitleStyle({ ...subtitleStyle, overrideAss: !subtitleStyle.overrideAss })}>
                  {subtitleStyle.overrideAss ? <Check size={13} /> : null}
                </button>
              </label>

              <span className="mpv-extras-title">Picture</span>
              {PLAYER_SHADERS.map((shader) => (
                <label key={shader.id} className="mpv-toggle">
                  <span>{shader.name}</span>
                  <button role="switch" aria-checked={shaders.includes(shader.id)} onClick={() => toggleShader(shader.id)}>
                    {shaders.includes(shader.id) ? <Check size={13} /> : null}
                  </button>
                </label>
              ))}
              <label className="mpv-toggle">
                <span>
                  Match refresh rate
                  {frameRate > 0 && formatRefreshMatch(frameRate) ? ` · ${formatRefreshMatch(frameRate)}` : ''}
                </span>
                <button
                  role="switch"
                  aria-checked={matchRefreshRate}
                  onClick={() => {
                    const next = !matchRefreshRate;
                    setMatchRefreshRate(next);
                    void engine.setRefreshRate?.(next ? refreshRateFor(frameRate) ?? 0 : 0);
                    flash(next ? 'Refresh rate matched' : 'Refresh rate released');
                  }}
                >
                  {matchRefreshRate ? <Check size={13} /> : null}
                </button>
              </label>
            </div>

            <label className="mpv-toggle">
              <span>Touch gestures</span>
              <button role="switch" aria-checked={settings.gestures} onClick={() => onSettingsChange({ gestures: !settings.gestures })}>
                {settings.gestures ? <Check size={13} /> : null}
              </button>
            </label>
            <label className="mpv-toggle">
              <span>Statistics</span>
              <button role="switch" aria-checked={statsOpen} onClick={() => setStatsOpen((open) => !open)}>
                {statsOpen ? <Check size={13} /> : null}
              </button>
            </label>
          </div>
        </PlayerMenu>
      </div>

      <AudioSubtitleDialog
        isOpen={audioSubDialogOpen}
        onClose={() => setAudioSubDialogOpen(false)}
        initialTab={audioSubDialogTab}
        audioTracks={audioTracks}
        currentAudio={currentAudio}
        onSelectAudio={(id) => {
          engine.selectAudio(id);
          flash('Audio track changed');
        }}
        textTracks={textTracks}
        currentText={currentText}
        onSelectText={(id) => {
          engine.selectText(id);
          flash(id ? 'Subtitle track changed' : 'Subtitles disabled');
        }}
        onLoadSubtitleFile={handleLoadSubtitleFile}
        onOpenDubbing={() => {
          setAudioSubDialogOpen(false);
          setControlsVisible(true);
          setMenu('dub');
        }}
        settings={settings}
        onSettingsChange={onSettingsChange}
        isAndroid={isAndroidApp()}
      />

      {!ready && !fatal && <div className="mpv-loading-hint"><CirclePlay size={16} /> Loading stream…</div>}
      <button className="mpv-collapse" onClick={() => setControlsVisible((visible) => !visible)} aria-label="Toggle controls">
        {controlsVisible ? <ChevronRight size={14} /> : <ChevronLeft size={14} />}
      </button>
    </div>
  );
};

export default MpvPlayer;
