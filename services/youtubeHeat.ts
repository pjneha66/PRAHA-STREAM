// "Most replayed": the heat map YouTube's own watch page draws over the seek
// bar. It arrives in the player response as `heatMarkers` — a hundred windows
// across the video, each with an intensity from 0 to 1 — inside the player's
// `multiMarkersPlayerBarRenderer`, beside the chapters.
//
// The parse is pure: `parseHeatMarkers` walks whatever shape the response has,
// `mostReplayed` finds the peak, and `heatSegments` turns the windows into what
// a bar draws.

export interface HeatMarker {
  startMs: number;
  /** How popular this window is: 0 to 1, YouTube's own normalized score. */
  intensity: number;
}

export interface HeatMap {
  durationMs: number;
  markers: HeatMarker[];
}

const TIME_KEY = /^(?:timeRangeStartMillis|startMillis|startMs|start)$/;
const INTENSITY_KEY = /^(?:heatMarkerIntensityScoreNormalized|intensityScoreNormalized|intensity)$/;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function numberOf(value: unknown): number | undefined {
  const parsed = typeof value === 'number' ? value : typeof value === 'string' ? Number(value) : Number.NaN;
  return Number.isFinite(parsed) ? parsed : undefined;
}

/** Every `heatMarkers` array anywhere in the response, whatever wraps it. */
function collectMarkerArrays(node: unknown, out: unknown[][], depth = 0): void {
  if (!isRecord(node) || depth > 12) return;
  for (const [key, value] of Object.entries(node)) {
    if (key === 'heatMarkers' && Array.isArray(value)) {
      out.push(value);
      continue;
    }
    if (Array.isArray(value)) {
      for (const entry of value) collectMarkerArrays(entry, out, depth + 1);
      continue;
    }
    collectMarkerArrays(value, out, depth + 1);
  }
}

function markerOf(entry: unknown): HeatMarker | undefined {
  if (!isRecord(entry)) return undefined;
  // Each window arrives wrapped: `heatMarkerRenderer` holds the two values.
  const inner = isRecord(entry.heatMarkerRenderer) ? entry.heatMarkerRenderer : entry;
  let startMs: number | undefined;
  let intensity: number | undefined;
  for (const [key, value] of Object.entries(inner)) {
    if (startMs === undefined && TIME_KEY.test(key)) startMs = numberOf(value);
    if (intensity === undefined && INTENSITY_KEY.test(key)) intensity = numberOf(value);
  }
  if (startMs === undefined || intensity === undefined) return undefined;
  return { startMs, intensity: Math.min(1, Math.max(0, intensity)) };
}

/**
 * The heat map in a player response, or `null` when the video has none —
 * most do not, and a video without a replayed peak simply has no graph.
 */
export function parseHeatMarkers(response: unknown): HeatMap | null {
  const arrays: unknown[][] = [];
  collectMarkerArrays(response, arrays);
  const markers = arrays
    .flat()
    .map(markerOf)
    .filter((marker): marker is HeatMarker => marker !== undefined)
    .sort((a, b) => a.startMs - b.startMs);
  if (markers.length < 2) return null;
  // The windows are even, so the last start plus one step is the end of the
  // video: YouTube sends no duration of its own with them.
  const step = markers[1].startMs - markers[0].startMs;
  const durationMs = markers[markers.length - 1].startMs + (step > 0 ? step : 0);
  return { durationMs, markers };
}

/** The window YouTube calls most replayed — the brightest one — or `null`. */
export function mostReplayed(heat: HeatMap | null): HeatMarker | null {
  if (!heat?.markers.length) return null;
  let peak = heat.markers[0];
  for (const marker of heat.markers) if (marker.intensity > peak.intensity) peak = marker;
  // A flat map has no most replayed part: YouTube shows none either.
  if (peak.intensity <= 0.05) return null;
  return peak;
}

export interface HeatBand {
  /** Where the band starts, 0 to 1 of the video. */
  from: number;
  /** How wide it is, 0 to 1 of the video. */
  width: number;
  /** 0 to 1 — what the bar draws its opacity from. */
  intensity: number;
}

/**
 * The windows as bands for a bar: neighbours of the same strength are joined,
 * so a bar draws a few bands rather than a hundred slivers.
 */
export function heatSegments(heat: HeatMap | null, steps = 4): HeatBand[] {
  if (!heat?.durationMs) return [];
  const bucket = (intensity: number) => Math.round(intensity * steps) / steps;
  const bands: HeatBand[] = [];
  for (const marker of heat.markers) {
    const intensity = bucket(marker.intensity);
    const from = marker.startMs / heat.durationMs;
    const width = Math.min(1, 1 / heat.markers.length);
    const last = bands[bands.length - 1];
    if (last && last.intensity === intensity && Math.abs(last.from + last.width - from) < 0.0005) {
      last.width += width;
      continue;
    }
    bands.push({ from, width, intensity });
  }
  return bands;
}

/** The peak as the watch page writes it: `Most replayed · 3:20`. */
export function mostReplayedLabel(marker: HeatMarker): string {
  const total = Math.max(0, Math.floor(marker.startMs / 1000));
  const minutes = Math.floor(total / 60);
  const seconds = total % 60;
  return `Most replayed · ${minutes}:${String(seconds).padStart(2, '0')}`;
}
