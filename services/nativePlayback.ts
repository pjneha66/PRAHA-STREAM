import type { NativeEngineHandle, NativeEngineId, NativeSnapshot } from './nativePlayerAdapter';
import { createNativeEngine } from './nativePlayerAdapter';
import { fallbackNotice, nextEngineInChain } from './playerSelection';
import type { PlayerEngineId } from '../types';
import { formatAudioCodec, formatSubtitleCodec, resolveLanguageName } from './subtitleService';
import { isReopenableFailure, playbackErrorMessage } from '../components/player/recovery';
import {
  LIVE_STALL_TICKS,
  WATCHDOG_TICK_MS,
  startupAction,
} from '../components/player/startupWatchdog';

/**
 * Starts playback on a native engine (mpv or Media3) and handles the fallback
 * to the next engine in the chain.
 *
 * The player hook owns the React state, so this module stays a plain controller:
 * it attaches the surface, loads the URL, mirrors the engine's snapshot into
 * callbacks, and reports a failure exactly once through `onFallback`. Nothing
 * here renders, and nothing here swallows an error into a dead click — every
 * failure path ends in either the next engine or `onFatal`.
 */

export interface NativePlaybackTrack {
  id: string;
  label: string;
  language?: string;
  languageName?: string | null;
  codec?: string | null;
  codecLabel?: string | null;
  isExternal?: boolean;
}

export interface NativePlaybackHandlers {
  onState(state: NativeSnapshot): void;
  onTracks(audio: NativePlaybackTrack[], text: NativePlaybackTrack[], currentAudio: string, currentText: string): void;
  onEnd(): void;
  /** Called once when this engine cannot play the source. */
  onFallback(message: string, nextId: PlayerEngineId | null): void;
}

export interface NativePlaybackOptions {
  engine: NativeEngineId;
  chain: readonly PlayerEngineId[];
  surface: HTMLElement;
  url: string;
  /** Raw URL to retry once when `url` is the local header proxy and fails. */
  fallbackUrl?: string;
  headers?: Record<string, string>;
  startSeconds?: number;
  autoplay: boolean;
  isLive?: boolean;
  volume: number;
  rate: number;
  handlers: NativePlaybackHandlers;
}

export interface NativePlaybackSession {
  handle: NativeEngineHandle;
  stop(): void;
}



/**
 * The session most recently started, if any. libmpv owns one global context and
 * Media3 one audio focus session, so a second session must always replace the
 * first — including one the player component no longer references because the
 * modal closed before its effect cleanup ran.
 */
let activeSession: NativePlaybackSession | null = null;

/**
 * Stop whatever native engine is currently running. Safe to call when nothing
 * is playing (the player modal calls it on close, which can happen after the
 * hook already tore its own session down).
 */
export function stopNativePlayback(): void {
  const session = activeSession;
  activeSession = null;
  session?.stop();
}

/**
 * Attaches and starts the engine. Returns synchronously with the session so the
 * caller can wire a teardown into its effect cleanup; the async start runs in
 * the background and reports problems through `handlers`.
 */
export function startNativePlayback(options: NativePlaybackOptions): NativePlaybackSession {
  const {
    engine, chain, surface, url, fallbackUrl, headers, startSeconds, autoplay, isLive, volume, rate, handlers,
  } = options;

  const handle = createNativeEngine(engine);  let stopped = false;
  let reported = false;
  let detach: (() => void) | null = null;
  let guard: number | null = null;
  let unsubscribers: Array<() => void> = [];

  let targetUrl = url;
  let retriedDirect = false;
  let sawOutput = false;
  let lastPosition = startSeconds ?? 0;
  let guardAttempt = 0;
  const startedAt = Date.now();
  let liveStallTicks = 0;
  let liveReloaded = false;
  let reopenedAfterError = false;
  /** The viewer paused (not merely buffering) — a stalled clock is expected. */
  let paused = false;

  const fail = (message: string) => {
    if (stopped || reported) return;
    reported = true;
    const next = nextEngineInChain(chain, engine);
    if (next) handlers.onFallback(fallbackNotice(engine, next), next);
    else handlers.onFallback(message, null);
  };

  const subscribe = () => {
    unsubscribers = [
      handle.onState((state) => {
        if (stopped) return;
        paused = state.paused && !state.buffering;
        // A source that has opened and reports a duration has produced output,
        // even while paused — without this an autoplay-off start never cleared
        // the start guard and was reported as "did not start" at the deadline.
        if (state.duration > 0) sawOutput = true;
        // Live HLS positions are relative to a sliding window and can move
        // backwards when the playlist rolls forward, even while video plays.
        if (Math.abs(state.currentTime - lastPosition) > 0.05) liveStallTicks = 0;
        if (state.currentTime > lastPosition + 0.05) sawOutput = true;
        if (state.currentTime > 0) lastPosition = state.currentTime;
        handlers.onState(state);
      }),
      handle.onTracks((tracks) => {
        if (stopped) return;
        const audio = tracks.filter((track) => track.type === 'audio');
        const text = tracks.filter((track) => track.type === 'sub');
        const audioTracks = audio.map((track, index) => ({
          id: `native-audio:${track.id}`,
          label: track.label || `Audio ${index + 1}`,
          language: track.language || undefined,
          languageName: resolveLanguageName(track.language),
          codec: track.codec || undefined,
          codecLabel: formatAudioCodec(track.codec),
        }));
        const textTracks = text.map((track, index) => ({
          id: `native-spu:${track.id}`,
          label: track.label || `Subtitle ${index + 1}`,
          language: track.language || undefined,
          languageName: resolveLanguageName(track.language),
          codec: track.codec || undefined,
          codecLabel: formatSubtitleCodec(track.codec),
          isExternal: track.external,
        }));
        const selectedAudio = audio.find((track) => track.selected);
        const selectedText = text.find((track) => track.selected);
        handlers.onTracks(
          audioTracks,
          textTracks,
          selectedAudio ? `native-audio:${selectedAudio.id}` : '',
          selectedText ? `native-spu:${selectedText.id}` : '',
        );
      }),
      handle.onEnd((reason, error) => {
        if (stopped) return;
        if (reason === 'Eof' || reason === 'EndFile' || reason === 'Stop') {
          handlers.onEnd();
          return;
        }
        fail(error || `Playback stopped (${reason}).`);
      }),
      handle.onError((message, details) => {
        if (stopped) return;
        const display = details && (details.code || details.httpStatus)
          ? playbackErrorMessage({ code: details.code, httpStatus: details.httpStatus, message })
          : message;
        // A transient error that playback recovers from is not a fallback: only
        // fail once nothing has been produced, or the engine has already told
        // us it stopped. The start guard covers the "never produced output" case.
        if (!sawOutput) {
          fail(display || 'The native player could not open this stream.');
          return;
        }
        // An IO failure after output means the stream was already playing and
        // the server dropped it: reopening the same source at the last position
        // usually succeeds, and is cheaper than falling to another engine.
        if (!isLive && !reopenedAfterError && isReopenableFailure(details?.code)) {
          reopenedAfterError = true;
          const resumeAt = lastPosition > 1 ? lastPosition : startSeconds;
          void handle.load(targetUrl, { headers, startSeconds: resumeAt, autoplay: true, isLive }).catch(() => {
            fail(display || 'This source could not be played.');
          });
          return;
        }
        fail(display || 'This source could not be played.');
      }),
    ];
  };

  const startGuard = window.setInterval(() => {
    if (stopped) return;
    if (!sawOutput) {
      const action = startupAction(Date.now() - startedAt, guardAttempt > 0);
      if (action === 'wait') return;
      if (action === 'fail') {
        window.clearInterval(startGuard);
        fail('This stream did not start.');
        return;
      }
      // One reload before giving up: the raw URL when a header proxy was in
      // use, otherwise the same source, because a single failed dial is often
      // a stale connection rather than a dead link.
      guardAttempt += 1;
      if (!retriedDirect && fallbackUrl && fallbackUrl !== targetUrl && !fallbackUrl.startsWith('magnet:')) {
        retriedDirect = true;
        targetUrl = fallbackUrl;
      }
      void handle.load(targetUrl, { headers, startSeconds, autoplay, isLive }).catch(() => {
        fail('This stream could not be opened.');
      });
      return;
    }
    // Output has been produced: only live streams get the freeze watchdog.
    if (!isLive) return;
    // A paused or backgrounded channel is not a frozen one — the clock stands
    // still on purpose there, and the old unconditional tick count reloaded
    // (and then dropped) a channel the viewer had simply paused.
    if (paused || document.hidden) { liveStallTicks = 0; return; }
    liveStallTicks += 1;
    if (liveStallTicks < LIVE_STALL_TICKS) return;
    liveStallTicks = 0;
    // Reconnect at the current live edge before handing off to the next engine.
    if (!liveReloaded) {
      liveReloaded = true;
      void handle.load(targetUrl, { headers, autoplay, isLive }).catch(() => {
        fail('This live stream froze.');
      });
      return;
    }
    window.clearInterval(startGuard);
    fail('This live stream froze.');
  }, WATCHDOG_TICK_MS);
  guard = startGuard;

  void (async () => {
    try {
      detach = await handle.attach(surface);
      if (stopped) {
        detach?.();
        detach = null;
        return;
      }
      subscribe();
      await handle.load(targetUrl, { headers, startSeconds, autoplay, isLive });
      if (stopped) return;
      await handle.setVolume(volume);
      await handle.setRate(rate);
      if (!autoplay) await handle.pause();
    } catch (error) {
      fail(error instanceof Error ? error.message : 'The native player could not start.');
    }
  })();

  const session: NativePlaybackSession = {
    handle,
    stop() {
      if (stopped) return;
      stopped = true;
      if (activeSession === session) activeSession = null;
      if (guard !== null) window.clearInterval(guard);
      guard = null;
      unsubscribers.forEach((off) => { try { off(); } catch { /* already detached */ } });
      unsubscribers = [];
      detach?.();
      detach = null;
      void handle.destroy();
    },
  };

  // Never leave a previous engine running underneath this one.
  const previous = activeSession;
  activeSession = session;
  previous?.stop();

  return session;
}
