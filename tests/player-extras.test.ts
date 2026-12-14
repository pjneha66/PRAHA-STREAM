import { describe, expect, it } from 'vitest';
import {
  PLAYER_SHADERS, SUBTITLE_DELAY_STEP, chapterAt, chapterMarks, chaptersFromMpv,
  clampSubtitleDelay, clampSubtitleStyle, DEFAULT_SUBTITLE_STYLE, formatRefreshMatch,
  formatSubtitleDelay, refreshRateFor, shaderChain, stepSubtitleDelay,
  subtitleStyleProperties,
} from '../services/playerExtras';

describe('player extras', () => {
  it('puts a chapter mark where its second falls on the bar', () => {
    const marks = chapterMarks([{ title: 'One', start: 0 }, { title: 'Two', start: 300 }], 1200);
    expect(marks.map((mark) => mark.percent)).toEqual([0, 25]);
    // A mark at or past the end has no bar to sit on, and one that repeats a
    // second would overlap the mark it repeats.
    expect(chapterMarks([{ title: 'End', start: 1200 }], 1200)).toEqual([]);
    expect(chapterMarks([{ title: 'A', start: 60 }, { title: 'B', start: 60 }], 600)).toHaveLength(1);
    expect(chapterMarks([{ title: 'X', start: 10 }], 0)).toEqual([]);
  });

  it('names the chapter a position is in, and the next one', () => {
    const chapters = [{ title: 'One', start: 0 }, { title: 'Two', start: 100 }, { title: 'Three', start: 200 }];
    const at = chapterAt(chapters, 150);
    expect(at.current?.title).toBe('Two');
    expect(at.next?.title).toBe('Three');
    expect(chapterAt(chapters, 5).index).toBe(0);
  });

  it('reads mpv’s chapter list and drops what has no time', () => {
    const chapters = chaptersFromMpv([
      { title: 'Two', time: 300 }, { title: '', time: 0 }, { title: 'No time' },
    ]);
    expect(chapters).toEqual([{ title: 'Chapter', start: 0 }, { title: 'Two', start: 300 }]);
    expect(chaptersFromMpv(undefined)).toEqual([]);
  });

  it('moves a subtitle by one step, inside the limit and on a 0.1 s grid', () => {
    expect(stepSubtitleDelay(0, 1)).toBeCloseTo(SUBTITLE_DELAY_STEP, 5);
    expect(stepSubtitleDelay(0.3, -1)).toBeCloseTo(0.2, 5);
    // Floating point must not drift a step off the grid: 0.3 − 0.1 is 0.19999…
    expect(stepSubtitleDelay(0.3, -1)).toBe(0.2);
    expect(clampSubtitleDelay(999)).toBe(60);
    expect(clampSubtitleDelay(Number.NaN)).toBe(0);
    expect(formatSubtitleDelay(0.4)).toBe('+0.4 s');
    expect(formatSubtitleDelay(-1.25)).toBe('-1.3 s');
    expect(formatSubtitleDelay(0)).toBe('0.0 s');
  });

  it('turns a style into the mpv properties libass reads', () => {
    const properties = subtitleStyleProperties({ fontSize: 52, bold: true, borderSize: 3, background: 0.5, overrideAss: true });
    expect(properties['sub-font-size']).toBe('52');
    expect(properties['sub-bold']).toBe('yes');
    expect(properties['sub-border-size']).toBe('3');
    expect(properties['sub-back-color']).toBe('#00000080');
    // Without this one, libass draws the script's own style and every size here
    // is ignored — which is why an ASS menu that misses it does nothing.
    expect(properties['sub-ass-override']).toBe('force');
  });

  it('clamps a style inside the readable range', () => {
    const clamped = clampSubtitleStyle({ fontSize: 400, borderSize: -3, background: 9 });
    expect(clamped.fontSize).toBe(96);
    expect(clamped.borderSize).toBe(0);
    expect(clamped.background).toBe(1);
    expect(clampSubtitleStyle({}).fontSize).toBe(DEFAULT_SUBTITLE_STYLE.fontSize);
  });

  it('builds a shader chain of the paths it was given, and none when empty', () => {
    const path = (file: string) => `/data/shaders/${file}`;
    expect(shaderChain([], path)).toBeUndefined();
    // The chain follows the shipped order, not the order they were switched on.
    expect(shaderChain(['sharpen-strong', 'sharpen'], path)).toBe('/data/shaders/sharpen.hook:/data/shaders/sharpen-strong.hook');
    expect(PLAYER_SHADERS.map((shader) => shader.id)).toEqual(['sharpen', 'sharpen-strong']);
  });

  it('matches a film to the refresh rate that shows it evenly', () => {
    expect(refreshRateFor(23.976)).toBe(24);
    expect(refreshRateFor(24)).toBe(24);
    // 25 Hz is a PAL panel's own rate and the smallest whole multiple of it.
    expect(refreshRateFor(25)).toBe(25);
    expect(refreshRateFor(25, [30, 50, 60])).toBe(50);
    // 30 fps on a 30 Hz panel is 1:1; nothing above it is smaller.
    expect(refreshRateFor(30)).toBe(30);
    expect(refreshRateFor(60)).toBe(60);
    // A rate no panel offers a multiple of: leave the display alone.
    expect(refreshRateFor(0)).toBeNull();
    expect(refreshRateFor(Number.NaN)).toBeNull();
    // A panel with neither 24 nor 48 cannot show a film evenly: leave it.
    expect(refreshRateFor(23.976, [30, 60])).toBeNull();
    expect(refreshRateFor(23.976, [50, 48])).toBe(48);
    expect(formatRefreshMatch(23.976)).toBe('23.976 fps → 24 Hz');
    expect(formatRefreshMatch(0)).toBeNull();
  });
});
