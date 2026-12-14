// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import {
  bandsFor, clampGain, clampSpeed, clampVolume, EQ_BANDS, EQ_PRESETS, formatSpeed, formatVolume,
  isPresetId, nextSpeed, speedLabel, SPEED_CHOICES, boostGain,
} from '../services/music/equalizer';
import { applyEqualizer, applyVolumeBoost, audioGraphAvailable } from '../services/music/audioGraph';

/** MeeTune's sound: a ten-band equalizer, a speed from 0.25x to 4x, 200% volume. */
describe('MeeTune sound', () => {
  it('draws ten bands and keeps every preset inside ±12 dB', () => {
    expect(EQ_BANDS).toHaveLength(10);
    for (const preset of EQ_PRESETS) {
      expect(preset.gains).toHaveLength(10);
      for (const gain of preset.gains) expect(Math.abs(gain)).toBeLessThanOrEqual(12);
    }
    expect(bandsFor('flat')).toEqual([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    expect(bandsFor('bass')[0]).toBeGreaterThan(0);
    expect(isPresetId('rock')).toBe(true);
    expect(isPresetId('custom')).toBe(false);
  });

  it('clamps a custom band, and fills the bands a preset does not give', () => {
    expect(clampGain(40)).toBe(12);
    expect(clampGain(-40)).toBe(-12);
    expect(clampGain(Number.NaN)).toBe(0);
    expect(bandsFor('custom', [6, -20])).toEqual([6, -12, 0, 0, 0, 0, 0, 0, 0, 0]);
  });

  it('steps the speed from 0.25x to 4x, and names its extremes', () => {
    expect(clampSpeed(0.1)).toBe(0.25);
    expect(clampSpeed(9)).toBe(4);
    // In 0.01 steps, the way MeeTune's song menu counts them.
    expect(clampSpeed(1.234)).toBe(1.23);
    expect(formatSpeed(1)).toBe('1x');
    expect(formatSpeed(1.5)).toBe('1.5x');
    expect(nextSpeed(1)).toBe(1.25);
    expect(nextSpeed(4)).toBe(SPEED_CHOICES[0]);
    // Nightcore above 1x, Slowed + reverb below it, neither at 1x.
    expect(speedLabel(1.25)).toBe('Nightcore');
    expect(speedLabel(0.8)).toBe('Slowed + reverb');
    expect(speedLabel(1)).toBe('');
    expect(speedLabel(1.1)).toBe('');
  });

  it('goes to 200% volume, and the part above 100% is the boost', () => {
    expect(clampVolume(3)).toBe(2);
    expect(clampVolume(-1)).toBe(0);
    expect(boostGain(0.85)).toBe(1);
    expect(boostGain(1.5)).toBe(1.5);
    expect(boostGain(2)).toBe(2);
    expect(formatVolume(1.2)).toBe('120%');
    expect(formatVolume(0.85)).toBe('85%');
  });

  it('plays the song without the equalizer where there is no graph', () => {
    // jsdom has no Web Audio: the player keeps the song, silent of bands.
    expect(audioGraphAvailable()).toBe(false);
    expect(() => applyEqualizer(null, [1, 2])).not.toThrow();
    expect(() => applyEqualizer(document.createElement('audio'), [1, 2])).not.toThrow();
    expect(() => applyVolumeBoost(document.createElement('audio'), 1.5)).not.toThrow();
  });
});
