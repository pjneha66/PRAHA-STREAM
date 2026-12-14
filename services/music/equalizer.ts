// MeeTune's sound: its equalizer and its speed, from
// https://github.com/yashoncode/meetube — the player menu carries a ten-band
// equalizer (presets or your own bands, applied live), a speed from 0.25x to 4x
// in 0.01 steps that a video's speed never changes, slowed + reverb and
// Nightcore, and a volume up to 200%.
//
// The decisions live here and are pure; `audioGraph.ts` puts them on the
// player's own audio element.

/** Ten bands, the centres MeeTune's equalizer draws. */
export const EQ_BANDS = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000] as const;

/** Its presets: no band moves, or a shape over the ten bands, in dB. */
export const EQ_PRESETS: ReadonlyArray<{ id: string; label: string; gains: readonly number[] }> = [
  { id: 'flat', label: 'Flat', gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
  { id: 'bass', label: 'Bass boost', gains: [8, 7, 6, 4, 1, 0, 0, 0, 0, 0] },
  { id: 'vocal', label: 'Vocal', gains: [-2, -2, 0, 3, 5, 5, 4, 1, 0, 0] },
  { id: 'rock', label: 'Rock', gains: [5, 4, 2, -1, -2, 0, 2, 4, 5, 5] },
  { id: 'jazz', label: 'Jazz', gains: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3] },
  { id: 'classical', label: 'Classical', gains: [3, 2, 1, 0, 0, 0, -1, -1, -2, -3] },
  { id: 'electronic', label: 'Electronic', gains: [5, 4, 2, 0, -2, 2, 1, 2, 4, 5] },
  { id: 'podcast', label: 'Podcast', gains: [-3, -2, -1, 2, 4, 4, 3, 2, 0, -1] },
  { id: 'loudness', label: 'Loudness', gains: [6, 4, 0, 0, -2, 0, 0, -2, 4, 6] },
];

/** One band's gain: -12 dB to +12 dB, MeeTune's range. */
export const EQ_GAIN_LIMIT = 12;

export function clampGain(gain: number): number {
  if (!Number.isFinite(gain)) return 0;
  return Math.min(EQ_GAIN_LIMIT, Math.max(-EQ_GAIN_LIMIT, gain));
}

/** A preset's bands, or a custom set clamped to the ten the equalizer draws. */
export function bandsFor(presetId: string, custom: readonly number[] = []): number[] {
  const preset = EQ_PRESETS.find((entry) => entry.id === presetId);
  if (preset) return [...preset.gains];
  return EQ_BANDS.map((_, index) => clampGain(custom[index] ?? 0));
}

export function isPresetId(id: string): boolean {
  return EQ_PRESETS.some((entry) => entry.id === id);
}

/** Its speed: 0.25x to 4x, in steps of 0.01 — a video's speed never changes. */
export const SPEED_MIN = 0.25;
export const SPEED_MAX = 4;
export const SPEED_STEP = 0.01;

export function clampSpeed(speed: number): number {
  if (!Number.isFinite(speed)) return 1;
  const stepped = Math.round(speed / SPEED_STEP) * SPEED_STEP;
  return Number(Math.min(SPEED_MAX, Math.max(SPEED_MIN, stepped)).toFixed(2));
}

/** The next speed in the player menu, wrapping from 4x back to 0.25x. */
export const SPEED_CHOICES = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4] as const;

export function nextSpeed(speed: number): number {
  const current = clampSpeed(speed);
  const next = SPEED_CHOICES.find((choice) => choice > current + 0.001);
  return next ?? SPEED_CHOICES[0];
}

/** A speed as the player menu writes it: `1.25x`, `0.5x`, `1x`. */
export function formatSpeed(speed: number): string {
  const value = clampSpeed(speed);
  return `${Number.isInteger(value) ? value : value.toFixed(2).replace(/0$/, '')}x`;
}

/**
 * What a speed is called: Nightcore above 1x, Slowed + reverb below it, and
 * neither at 1x — the two names MeeTune's song menu uses.
 */
export function speedLabel(speed: number): 'Nightcore' | 'Slowed + reverb' | '' {
  const value = clampSpeed(speed);
  if (value >= 1.25) return 'Nightcore';
  if (value <= 0.8) return 'Slowed + reverb';
  return '';
}

/** Its volume goes to 200%: 0 to 2, the part above 1 carried by a gain node. */
export const VOLUME_MAX = 2;

export function clampVolume(volume: number): number {
  if (!Number.isFinite(volume)) return 1;
  return Math.min(VOLUME_MAX, Math.max(0, Number(volume.toFixed(2))));
}

/** The extra gain a volume over 100% needs — 1 below 100%, up to 2 at 200%. */
export function boostGain(volume: number): number {
  const value = clampVolume(volume);
  return Math.max(1, value);
}

/** A volume as the player writes it: `85%`, `120%`. */
export function formatVolume(volume: number): string {
  return `${Math.round(clampVolume(volume) * 100)}%`;
}
