import { describe, expect, it } from 'vitest';
import {
  heatSegments, mostReplayed, mostReplayedLabel, parseHeatMarkers,
} from '../services/youtubeHeat';

/** Wraps [markers] the way YouTube's player response does. */
function response(markers: Array<{ start: number; intensity: number }>, durationMs = 100_000) {
  return {
    playerOverlays: {
      playerOverlayRenderer: {
        decoratedPlayerBarRenderer: {
          decoratedPlayerBarRenderer: {
            playerBar: {
              multiMarkersPlayerBarRenderer: {
                markersMap: [
                  {
                    key: 'HEATMAP',
                    value: {
                      heatmap: {
                        heatMarkers: markers.map(({ start, intensity }) => ({
                          heatMarkerRenderer: {
                            timeRangeStartMillis: start,
                            heatMarkerIntensityScoreNormalized: intensity,
                          },
                        })),
                        timeRangeStartMillis: 0,
                        timeRangeEndMillis: durationMs,
                      },
                    },
                  },
                ],
              },
            },
          },
        },
      },
    },
  };
}

describe('most replayed', () => {
  it('reads the heat windows YouTube wraps in its player response', () => {
    const heat = parseHeatMarkers(response([
      { start: 0, intensity: 0.1 },
      { start: 10_000, intensity: 0.9 },
      { start: 20_000, intensity: 0.4 },
    ]));
    expect(heat?.markers).toEqual([
      { startMs: 0, intensity: 0.1 },
      { startMs: 10_000, intensity: 0.9 },
      { startMs: 20_000, intensity: 0.4 },
    ]);
    // The windows are even, so the last start plus one step is the video's end.
    expect(heat?.durationMs).toBe(30_000);
  });

  it('has no graph for a video without one, or a flat one', () => {
    expect(parseHeatMarkers({ videoDetails: { videoId: 'x' } })).toBeNull();
    expect(parseHeatMarkers(response([{ start: 0, intensity: 0.5 }]))).toBeNull();
    // A flat map has no most replayed part, and YouTube shows none either.
    expect(mostReplayed(parseHeatMarkers(response([
      { start: 0, intensity: 0.02 },
      { start: 10_000, intensity: 0.03 },
    ])))).toBeNull();
  });

  it('finds the brightest window and writes it as the watch page does', () => {
    const heat = parseHeatMarkers(response([
      { start: 0, intensity: 0.2 },
      { start: 60_000, intensity: 0.95 },
      { start: 120_000, intensity: 0.3 },
    ]));
    const peak = mostReplayed(heat);
    expect(peak?.startMs).toBe(60_000);
    expect(mostReplayedLabel(peak!)).toBe('Most replayed · 1:00');
  });

  it('draws a few bands, not a hundred slivers', () => {
    const heat = parseHeatMarkers(response([
      { start: 0, intensity: 0.1 },
      { start: 10_000, intensity: 0.1 },
      { start: 20_000, intensity: 0.9 },
      { start: 30_000, intensity: 0.92 },
      { start: 40_000, intensity: 0.2 },
    ]));
    const bands = heatSegments(heat);
    // Neighbours of the same strength are joined: 0.1+0.1, 0.9+0.92, 0.2.
    expect(bands).toHaveLength(3);
    // Each window is a fifth of the video: two of them are 40% of it.
    expect(bands[0]).toMatchObject({ from: 0, width: 0.4, intensity: 0 });
    expect(bands[1]).toMatchObject({ from: 0.4, width: 0.4, intensity: 1 });
    expect(bands[2]).toMatchObject({ from: 0.8, width: 0.2, intensity: 0.25 });
    expect(heatSegments(null)).toEqual([]);
  });
});
