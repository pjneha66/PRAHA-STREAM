/**
 * How long a native engine may go without producing output before it is
 * reloaded, and how long it gets in total before the source is declared dead.
 *
 * Ported from NuvioMobile's MpvStartupWatchdogPolicy.kt. Nuvio also separates
 * "waiting for a surface" and "idle after load", which this player cannot see:
 * the surface is attached before the load and mpv's idle event is not exposed
 * here. What transfers is the part bounded by output: a stall window, one
 * reload, and a shorter absolute deadline that no reload extends.
 */
export const WATCHDOG_TICK_MS = 2_000;

/** No output for this long: reload once (same source, or the raw URL). */
export const START_STALL_MS = 20_000;

/** No output by this point, reload included: the source did not start. */
export const START_ABSOLUTE_MS = 30_000;

/** Consecutive ticks without forward progress that count as a live freeze. */
export const LIVE_STALL_TICKS = 6;

export type StartupAction = 'wait' | 'reload' | 'fail';

/**
 * @param elapsedMs time since the engine was asked to load
 * @param reloaded whether the one allowed reload has already happened
 */
export function startupAction(elapsedMs: number, reloaded: boolean): StartupAction {
  if (elapsedMs < START_STALL_MS) return 'wait';
  if (!reloaded) return 'reload';
  return elapsedMs >= START_ABSOLUTE_MS ? 'fail' : 'wait';
}
