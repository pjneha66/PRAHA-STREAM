import type { NightModeId, PlayerSettings } from '../types';
import { Capacitor } from '@capacitor/core';
import { PrahaMedia3, type Media3BufferTuning } from './media3Bridge';

/**
 * Player settings the native side reads before it builds a session: night mode
 * and load-control overrides. Sanitized here as well as in Kotlin so the
 * sliders can never produce min > max, and a stale persisted settings file
 * cannot either.
 */

export const NIGHT_MODES: NightModeId[] = ['off', 'light', 'medium', 'strong'];

export function normalizeNightMode(value: unknown): NightModeId {
  return NIGHT_MODES.includes(value as NightModeId) ? (value as NightModeId) : 'off';
}

const MIN_BUFFER_SEC = 5;
const MAX_BUFFER_SEC = 300;
const MAX_REBUFFER_SEC = 120;
const MAX_BACK_SEC = 120;
const MAX_CACHE_MB = 512;

const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));

const seconds = (value: unknown, fallback: number) =>
  Number.isFinite(Number(value)) ? Number(value) : fallback;

export interface BufferTuningLimits {
  readonly MAX_BUFFER_SEC: number;
  readonly MAX_REBUFFER_SEC: number;
  readonly MAX_BACK_SEC: number;
  readonly MAX_CACHE_MB: number;
}

export const BUFFER_TUNING_LIMITS: BufferTuningLimits = {
  MAX_BUFFER_SEC,
  MAX_REBUFFER_SEC,
  MAX_BACK_SEC,
  MAX_CACHE_MB,
};

/** Player settings → the exact payload the Media3 plugin clamps and applies. */
export function bufferTuningFor(player: Partial<PlayerSettings>): Media3BufferTuning {
  const minSec = clamp(seconds(player.bufferMinSec, 15), MIN_BUFFER_SEC, MAX_BUFFER_SEC);
  const maxSec = clamp(seconds(player.bufferMaxSec, 45), minSec, MAX_BUFFER_SEC);
  const startSec = clamp(seconds(player.bufferStartSec, 5), 1, minSec);
  const rebufferSec = clamp(seconds(player.bufferRebufferSec, 3), 1, Math.max(minSec, MAX_REBUFFER_SEC));
  const backSec = clamp(seconds(player.bufferBackSec, 10), 0, MAX_BACK_SEC);
  const cacheMb = clamp(seconds(player.bufferCacheMb, 0), 0, MAX_CACHE_MB);
  return {
    enabled: player.bufferTuning === true,
    minBufferMs: Math.round(minSec * 1_000),
    maxBufferMs: Math.round(maxSec * 1_000),
    bufferForPlaybackMs: Math.round(startSec * 1_000),
    bufferForPlaybackAfterRebufferMs: Math.round(rebufferSec * 1_000),
    backBufferMs: Math.round(backSec * 1_000),
    cacheSizeMb: Math.round(cacheMb),
  };
}

/** Pushes the current settings to Media3. No-op on web or with mpv selected. */
export async function applyPlaybackTuning(player: Partial<PlayerSettings> | null | undefined): Promise<void> {
  if (!player || !Capacitor.isNativePlatform() || !Capacitor.isPluginAvailable('PrahaMedia3')) return;
  const nightMode = normalizeNightMode(player.nightMode);
  await Promise.all([
    PrahaMedia3.setNightMode({ mode: nightMode }).catch(() => undefined),
    PrahaMedia3.setBufferSettings(bufferTuningFor(player)).catch(() => undefined),
  ]);
}
