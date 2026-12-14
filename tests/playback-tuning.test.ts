import { describe, it, expect } from 'vitest';
import { DEFAULT_PLAYER_SETTINGS } from '../data/defaults';
import {
  BUFFER_TUNING_LIMITS,
  bufferTuningFor,
  normalizeNightMode,
} from '../services/playbackTuning';

describe('playback tuning', () => {
  it('maps the shipped defaults to the RAM-tier profile', () => {
    expect(bufferTuningFor(DEFAULT_PLAYER_SETTINGS)).toEqual({
      enabled: false,
      minBufferMs: 15_000,
      maxBufferMs: 45_000,
      bufferForPlaybackMs: 5_000,
      bufferForPlaybackAfterRebufferMs: 3_000,
      backBufferMs: 10_000,
      cacheSizeMb: 0,
    });
  });

  it('converts enabled seconds to milliseconds', () => {
    const wiring = bufferTuningFor({
      ...DEFAULT_PLAYER_SETTINGS,
      bufferTuning: true,
      bufferMinSec: 30,
      bufferMaxSec: 90,
      bufferStartSec: 8,
      bufferRebufferSec: 5,
      bufferBackSec: 20,
      bufferCacheMb: 256,
    });
    expect(wiring).toEqual({
      enabled: true,
      minBufferMs: 30_000,
      maxBufferMs: 90_000,
      bufferForPlaybackMs: 8_000,
      bufferForPlaybackAfterRebufferMs: 5_000,
      backBufferMs: 20_000,
      cacheSizeMb: 256,
    });
  });

  it('clamps min <= max and start <= min', () => {
    const wiring = bufferTuningFor({
      bufferTuning: true,
      bufferMinSec: 60,
      bufferMaxSec: 10,
      bufferStartSec: 90,
      bufferRebufferSec: 0,
      bufferBackSec: -5,
      bufferCacheMb: 9_999,
    });
    expect(wiring.minBufferMs).toBe(60_000);
    expect(wiring.maxBufferMs).toBe(60_000);
    expect(wiring.bufferForPlaybackMs).toBe(60_000);
    expect(wiring.bufferForPlaybackAfterRebufferMs).toBe(1_000);
    expect(wiring.backBufferMs).toBe(0);
    expect(wiring.cacheSizeMb).toBe(BUFFER_TUNING_LIMITS.MAX_CACHE_MB);
  });

  it('clamps impossible minimums and tolerates NaN', () => {
    const wiring = bufferTuningFor({
      bufferTuning: true,
      bufferMinSec: 1,
      bufferMaxSec: Number.NaN,
      bufferStartSec: 0,
      bufferRebufferSec: Number.NaN,
      bufferBackSec: 999,
      bufferCacheMb: Number.NaN,
    });
    expect(wiring.minBufferMs).toBe(5_000);
    expect(wiring.maxBufferMs).toBe(45_000);
    expect(wiring.bufferForPlaybackMs).toBe(1_000);
    expect(wiring.bufferForPlaybackAfterRebufferMs).toBe(3_000);
    expect(wiring.backBufferMs).toBe(120_000);
    expect(wiring.cacheSizeMb).toBe(0);
  });

  it('accepts only known night modes', () => {
    expect(normalizeNightMode('strong')).toBe('strong');
    expect(normalizeNightMode('MEDIUM')).toBe('off');
    expect(normalizeNightMode('loud')).toBe('off');
    expect(normalizeNightMode(undefined)).toBe('off');
  });
});
