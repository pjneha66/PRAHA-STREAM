/**
 * The player extras VyseTV has and PRAHA did not: chapter marks on the seek
 * bar, a subtitle sync panel, an ASS style menu, a mini player, an upscaling
 * shader chain, and refresh-rate matching.
 *
 * Everything a decision needs is here and pure, so each one is pinned by a test
 * instead of by a phone: what a mark's offset is, how far one ● press moves a
 * subtitle, which mpv properties a style becomes, which rates can show a frame
 * rate evenly, and how a shader chain is written.
 */

// ── Chapter marks ───────────────────────────────────────────────────────────

export interface PlayerChapter {
  title: string;
  /** Where the chapter begins, in seconds. */
  start: number;
}

export interface ChapterMark extends PlayerChapter {
  /** Where its mark sits on the bar, 0–100. */
  percent: number;
}

/**
 * Chapter marks for one duration. A chapter at or past the end has no bar to
 * sit on, and two chapters at the same second would overlap — both are
 * dropped, because a mark nobody can hit is worse than no mark.
 */
export function chapterMarks(chapters: PlayerChapter[], durationSeconds: number): ChapterMark[] {
  if (!Number.isFinite(durationSeconds) || durationSeconds <= 0) return [];
  const out: ChapterMark[] = [];
  const seen = new Set<number>();
  for (const chapter of chapters) {
    const start = Number(chapter?.start);
    if (!Number.isFinite(start) || start < 0 || start >= durationSeconds) continue;
    if (seen.has(Math.round(start))) continue;
    seen.add(Math.round(start));
    out.push({ ...chapter, start, percent: (start / durationSeconds) * 100 });
  }
  return out.sort((a, b) => a.start - b.start);
}

/** The chapter a position is in, and the next one — for a "Chapter 3 · 12:40" label. */
export function chapterAt(
  chapters: PlayerChapter[],
  positionSeconds: number,
): { current?: PlayerChapter; next?: PlayerChapter; index: number } {
  let index = -1;
  for (let i = 0; i < chapters.length; i += 1) {
    if (positionSeconds >= chapters[i].start) index = i;
    else break;
  }
  return {
    current: index >= 0 ? chapters[index] : undefined,
    next: chapters[index + 1],
    index,
  };
}

/** Parses mpv's `chapter-list` titles-times, which arrive as `count` + `$i/title|time`. */
export function chaptersFromMpv(
  rows: Array<{ title?: string; time?: number }> | undefined,
): PlayerChapter[] {
  if (!Array.isArray(rows)) return [];
  return rows
    .map((row) => ({
      title: String(row?.title ?? '').trim() || 'Chapter',
      start: Number(row?.time),
    }))
    .filter((chapter) => Number.isFinite(chapter.start) && chapter.start >= 0)
    .sort((a, b) => a.start - b.start);
}

// ── Subtitle sync ───────────────────────────────────────────────────────────

/** One press of the sync panel's arrows, in seconds. */
export const SUBTITLE_DELAY_STEP = 0.1;
/** The furthest a subtitle may be moved, in seconds. */
export const SUBTITLE_DELAY_LIMIT = 60;

/** Rounds away from zero on both sides, so −0.25 is −0.3 and not −0.2. */
const round = (value: number) => (value < 0 ? -Math.round(-value * 10) / 10 : Math.round(value * 10) / 10);

/** Keeps a delay inside the limit and on a 0.1 s grid. */
export function clampSubtitleDelay(delay: number): number {
  if (!Number.isFinite(delay)) return 0;
  return round(Math.max(-SUBTITLE_DELAY_LIMIT, Math.min(SUBTITLE_DELAY_LIMIT, delay)));
}

/** One press moves the subtitle later (+) or earlier (−). */
export function stepSubtitleDelay(delay: number, direction: 1 | -1): number {
  return clampSubtitleDelay(round(delay) + direction * SUBTITLE_DELAY_STEP);
}

/** `+0.4 s`, `-1.2 s`, or `0.0 s`: a sign is always shown, so a reader sees it. */
export function formatSubtitleDelay(delay: number): string {
  const value = clampSubtitleDelay(delay);
  return `${value > 0 ? '+' : value < 0 ? '-' : ''}${Math.abs(value).toFixed(1)} s`;
}

// ── ASS style menu ──────────────────────────────────────────────────────────

export interface SubtitleStyle {
  /** Text size in points, as libass draws it. */
  fontSize: number;
  bold: boolean;
  /** Outline width in points. */
  borderSize: number;
  /** Box behind the text, 0–1 alpha. */
  background: number;
  /** Move ASS subtitles off their own styling and onto these settings. */
  overrideAss: boolean;
}

export const DEFAULT_SUBTITLE_STYLE: SubtitleStyle = {
  fontSize: 46,
  bold: false,
  borderSize: 2.6,
  background: 0.3,
  overrideAss: false,
};

export const SUBTITLE_STYLE_LIMITS = {
  fontSize: { min: 20, max: 96, step: 2 },
  borderSize: { min: 0, max: 8, step: 0.2 },
  background: { min: 0, max: 1, step: 0.05 },
} as const;

/** The style, inside the limits libass stays readable within. */
export function clampSubtitleStyle(style: Partial<SubtitleStyle>): SubtitleStyle {
  const pick = (value: unknown, fallback: number, min: number, max: number) => {
    const number = Number(value);
    return Number.isFinite(number) ? Math.min(max, Math.max(min, number)) : fallback;
  };
  return {
    fontSize: Math.round(pick(style.fontSize, DEFAULT_SUBTITLE_STYLE.fontSize, 20, 96)),
    bold: style.bold === true,
    borderSize: Math.round(pick(style.borderSize, DEFAULT_SUBTITLE_STYLE.borderSize, 0, 8) * 10) / 10,
    background: Math.round(pick(style.background, DEFAULT_SUBTITLE_STYLE.background, 0, 1) * 100) / 100,
    overrideAss: style.overrideAss === true,
  };
}

/**
 * The style as mpv properties. `sub-ass-override=force` is what makes a style
 * menu apply to ASS subtitles at all: without it libass draws the script's own
 * styling and every size here is ignored.
 */
export function subtitleStyleProperties(style: SubtitleStyle): Record<string, string> {
  const clamped = clampSubtitleStyle(style);
  // libass's own opacity scale is 1 → opaque; mpv takes it as a float.
  const background = clamped.background.toFixed(2);
  return {
    'sub-font-size': String(clamped.fontSize),
    'sub-bold': clamped.bold ? 'yes' : 'no',
    'sub-border-size': String(clamped.borderSize),
    'sub-back-color': `#000000${Math.round(clamped.background * 255).toString(16).padStart(2, '0').toUpperCase()}`,
    'sub-ass-override': clamped.overrideAss ? 'force' : 'no',
  };
}

// ── Upscaling shaders ───────────────────────────────────────────────────────

/**
 * The user shaders PRAHA ships, as `.hook` files under `public/shaders/`.
 *
 * They are the two this repository can actually load: a mild and a strong
 * 3×3 unsharp mask, written in mpv's hook syntax. Anime4K and ArtCNN are
 * VyseTV's own assets and are not here; listing them would offer a chain
 * libmpv cannot open, which reads as a broken setting rather than a missing
 * one. The native side unpacks these into the app's files dir at `initialize`
 * and answers that path, because `glsl-shaders` takes paths, not assets.
 */
export const PLAYER_SHADERS = [
  { id: 'sharpen', name: 'Sharpen (mild)', file: 'sharpen.hook' },
  { id: 'sharpen-strong', name: 'Sharpen (strong)', file: 'sharpen-strong.hook' },
] as const;

export type PlayerShaderId = typeof PLAYER_SHADERS[number]['id'];

/**
 * mpv's `glsl-shaders` value: the enabled shaders' paths, joined by `:`.
 * `undefined` when none is enabled, because mpv reads an empty string as "none
 * set" but a stale one as a chain it must still find on disk.
 */
export function shaderChain(
  enabled: PlayerShaderId[],
  pathOf: (file: string) => string,
): string | undefined {
  const files = PLAYER_SHADERS
    .filter((shader) => enabled.includes(shader.id))
    .map((shader) => pathOf(shader.file));
  return files.length ? files.join(':') : undefined;
}

// ── Refresh-rate matching ───────────────────────────────────────────────────

/** The rates a phone panel commonly offers, in Hz. */
export const COMMON_REFRESH_RATES = [24, 25, 30, 48, 50, 60, 90, 120, 144] as const;

/**
 * The refresh rate that shows `frameRate` evenly: the smallest rate that is an
 * integer multiple of it, so the picture repeats a whole number of times per
 * refresh. A 23.976 film wants 24 (1:1); a 25 fps show wants 25, which is what
 * a PAL panel offers, and 50 only when the panel has no 25. `null` when no rate
 * is a multiple, so the caller leaves the display alone rather than picking a
 * rate that judders.
 */
export function refreshRateFor(frameRate: number, supported: readonly number[] = COMMON_REFRESH_RATES): number | null {
  if (!Number.isFinite(frameRate) || frameRate <= 0) return null;
  const rates = [...supported].filter((rate) => Number.isFinite(rate) && rate > 0).sort((a, b) => a - b);
  if (!rates.length) return null;
  // 23.976 is 24 with a 0.1 % pull-down, and 29.97 is 30: compare on the
  // whole rate, because no panel offers the fractional one.
  const whole = Math.round(frameRate);
  for (const rate of rates) {
    const multiple = Math.round(rate / whole);
    if (multiple >= 1 && Math.abs(rate - whole * multiple) <= 0.5) return rate;
  }
  return null;
}

/** `23.976 fps → 24 Hz`, or `null` when the display should be left alone. */
export function formatRefreshMatch(frameRate: number, supported?: readonly number[]): string | null {
  const rate = refreshRateFor(frameRate, supported);
  if (rate === null) return null;
  return `${frameRate.toFixed(3).replace(/0+$/, '').replace(/\.$/, '')} fps → ${rate} Hz`;
}
