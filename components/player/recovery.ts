/** Bounded recovery: no retries while paused, seeking, hidden or after exhaustion. */
export const STALL_TIMEOUT_MS = 15_000;
export const MAX_STALL_RETRIES = 2;
export const STABLE_PLAYBACK_SECONDS = 20;

export function stallAction(stalledMs: number, attempts: number, eligible: boolean): 'wait' | 'retry' | 'fail' {
  if (!eligible || stalledMs < STALL_TIMEOUT_MS) return 'wait';
  return attempts < MAX_STALL_RETRIES ? 'retry' : 'fail';
}

/**
 * LibVLC's Buffering event carries a 0–100 fill percentage in `detail.buffer`,
 * NOT a `buffering` boolean. It fires repeatedly throughout healthy playback.
 * The loading spinner must only appear for the initial fill — showing it while
 * `playing` is true leaves the spinner stuck on top of moving video.
 */
export function vlcBufferingToWaiting(buffer: unknown, playing: boolean): boolean {
  const value = Number(buffer);
  if (!Number.isFinite(value)) return false;
  return !playing && value < 95;
}

/**
 * Container/codec support varies across Android versions and WebView builds.
 * Add a concrete hint when the URL or engine format names a known trouble spot
 * instead of leaving the user with a generic "unsupported" message.
 */
export function formatSupportHint(url: string, format?: string): string {
  const value = `${url || ''} ${format || ''}`.toLowerCase();
  if (/\.mkv\b|\bmkv\b|\bhevc\b|\bh\.?265\b/.test(value)) {
    return 'MKV/HEVC needs a device with HEVC hardware decoding; VLC or mpv usually plays it better.';
  }
  if (/\be-?ac3\b|\bac3\b|\bdts\b|\btruehd\b/.test(value)) {
    return 'It uses AC-3/E-AC-3/DTS audio, which some WebViews cannot decode — try an external player.';
  }
  if (/\bflv\b/.test(value)) {
    return 'FLV support varies by device — try an external player if the picture stays black.';
  }
  if (/\.ts\b|\bmpeg-?ts\b/.test(value)) {
    return 'MPEG-TS can fail in WebView on some devices — try an external player.';
  }
  return '';
}

export function mediaErrorMessage(code?: number, url?: string, format?: string): string {
  let base: string;
  switch (code) {
    case 1: base = 'Playback was interrupted. Retry or choose another source.'; break;
    case 2: base = 'The video network request failed. Check your connection or try another source.'; break;
    case 3: base = 'The video could not be decoded. Try another format or an external player.'; break;
    case 4: base = 'This format or source is not supported by this player. Try another source or an external player.'; break;
    default: base = 'This source could not be played. Retry or choose another source.';
  }
  const hint = url || format ? formatSupportHint(url || '', format) : '';
  return hint ? `${base} ${hint}` : base;
}

// ── Native (Media3) failure descriptions ─────────────────────────────────
// Ported from NuvioMobile's PlaybackErrorMessages.kt: an HTTP status is turned
// into the reason a viewer understands, because "HTTP 403" alone says nothing
// about what to do next.

/** A plain-language reason for an HTTP status, or '' when there is none. */
export function httpStatusExplanation(status?: number): string {
  if (!status) return '';
  if (status === 401 || status === 410) return 'The link expired. Pick another source.';
  if (status === 404) return 'The source removed this file. Pick another source.';
  if (status === 429) return 'The source is rate-limiting requests. Wait a moment or pick another source.';
  if (status >= 500) return 'The source is temporarily unavailable. Try again or pick another source.';
  if (status >= 400) return 'The source refused the request. Pick another source or open it in an external player.';
  return '';
}

/**
 * Media3 error codes where reopening the same source at the current position
 * may succeed: the connection closed under a stream that was already playing,
 * or the server no longer serves the byte range it was reading.
 */
const REOPENABLE_CODES = new Set([
  'ERROR_CODE_IO_UNSPECIFIED',
  'ERROR_CODE_IO_NETWORK_CONNECTION_FAILED',
  'ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT',
  'ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE',
]);

export function isReopenableFailure(code?: string): boolean {
  return Boolean(code && REOPENABLE_CODES.has(code));
}

const CONTAINER_PARSE_CODES = new Set([
  'ERROR_CODE_PARSING_CONTAINER_MALFORMED',
  'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
  'ERROR_CODE_PARSING_MANIFEST_MALFORMED',
  'ERROR_CODE_PARSING_MANIFEST_UNSUPPORTED',
]);

const DECODER_CODES = new Set([
  'ERROR_CODE_DECODER_INIT_FAILED',
  'ERROR_CODE_DECODER_QUERY_FAILED',
  'ERROR_CODE_DECODING_FAILED',
]);

export interface PlaybackFailureDetails {
  /** Media3's `errorCodeName`, e.g. `ERROR_CODE_IO_BAD_HTTP_STATUS`. */
  code?: string;
  /** HTTP status from an InvalidResponseCodeException, when the request was answered. */
  httpStatus?: number;
  /** The engine's own message, used when no specific mapping applies. */
  message?: string;
  url?: string;
  format?: string;
}

/** The text shown when a native engine fails. */
export function playbackErrorMessage(details: PlaybackFailureDetails): string {
  const { code, httpStatus, message, url, format } = details;
  const hint = url || format ? formatSupportHint(url || '', format) : '';
  const withHint = (base: string) => (hint ? `${base} ${hint}` : base);

  if (httpStatus) {
    const explanation = httpStatusExplanation(httpStatus);
    const head = `HTTP ${httpStatus}${code ? ` [${code}]` : ''}.`;
    return explanation ? `${head} ${explanation}` : head;
  }
  if (code && CONTAINER_PARSE_CODES.has(code)) {
    return withHint('The source returned something that is not playable video. Pick another source.');
  }
  if (code && DECODER_CODES.has(code)) {
    return withHint('This device could not start decoding the stream. Pick another source or an external player.');
  }
  return withHint(message?.trim() || 'This source could not be played. Pick another source.');
}

// ── Buffering / reconnecting UX helpers ─────────────────────────────────
export type RecoveryState = 'idle' | 'loading' | 'reconnecting' | 'failed';

export function isLoadingState(buffer: unknown, playing: boolean): boolean {
  return vlcBufferingToWaiting(buffer, playing);
}

export function isReconnecting(stalledMs: number, attempts: number, eligible: boolean): boolean {
  return stallAction(stalledMs, attempts, eligible) === 'retry';
}

export function recoveryState(input: {
  buffer?: unknown;
  playing?: boolean;
  stalledMs?: number;
  attempts?: number;
  eligible?: boolean;
  failed?: boolean;
}): RecoveryState {
  if (input.failed) return 'failed';
  if (input.playing) return 'idle';
  const stalledMs = input.stalledMs ?? 0;
  const attempts = input.attempts ?? 0;
  const eligible = input.eligible ?? true;
  if (stallAction(stalledMs, attempts, eligible) === 'retry') return 'reconnecting';
  if (vlcBufferingToWaiting(input.buffer, Boolean(input.playing))) return 'loading';
  return 'idle';
}

export function canManualRetry(failed: boolean, attempts: number): boolean {
  return Boolean(failed) || attempts >= MAX_STALL_RETRIES;
}

export function retryLabel(): string {
  return 'Retry';
}

// Aliases for alternate naming used by callers/tests.
export const loadingState = isLoadingState;
export const reconnectingState = isReconnecting;
export const manualRetryAllowed = canManualRetry;
