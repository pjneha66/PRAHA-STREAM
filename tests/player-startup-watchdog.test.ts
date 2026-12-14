import { describe, it, expect } from 'vitest';
import {
  LIVE_STALL_TICKS,
  START_ABSOLUTE_MS,
  START_STALL_MS,
  WATCHDOG_TICK_MS,
  startupAction,
} from '../components/player/startupWatchdog';

describe('native startup watchdog', () => {
  it('waits for the whole stall window before touching the source', () => {
    expect(START_STALL_MS).toBe(20_000);
    expect(startupAction(0, false)).toBe('wait');
    expect(startupAction(START_STALL_MS - 1, false)).toBe('wait');
    expect(startupAction(START_STALL_MS - WATCHDOG_TICK_MS, false)).toBe('wait');
  });

  it('reloads exactly once at the stall window', () => {
    expect(startupAction(START_STALL_MS, false)).toBe('reload');
    expect(startupAction(START_STALL_MS + WATCHDOG_TICK_MS, false)).toBe('reload');
  });

  it('waits after the reload, then fails at the absolute deadline', () => {
    expect(START_ABSOLUTE_MS).toBeGreaterThan(START_STALL_MS);
    expect(startupAction(START_STALL_MS, true)).toBe('wait');
    expect(startupAction(START_ABSOLUTE_MS - 1, true)).toBe('wait');
    expect(startupAction(START_ABSOLUTE_MS, true)).toBe('fail');
  });

  it('never extends the absolute deadline with another reload', () => {
    expect(startupAction(START_ABSOLUTE_MS + 60_000, true)).toBe('fail');
  });
});

describe('live freeze budget', () => {
  it('counts six two-second ticks before reconnecting', () => {
    expect(LIVE_STALL_TICKS).toBe(6);
    expect(LIVE_STALL_TICKS * WATCHDOG_TICK_MS).toBe(12_000);
  });
});
