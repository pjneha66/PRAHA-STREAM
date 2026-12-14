// @vitest-environment jsdom
import { beforeEach, describe, expect, it, vi } from 'vitest';

/**
 * A live stream's first `play()` is aborted by the stream's own redirect while
 * it loads. Seen live in Chromium: one `play()` call, no `src` change, no pause,
 * and the promise rejected with AbortError — so the bar read "Playback was
 * refused. Tap play to try again." for a station that was still loading.
 */
vi.mock('../services/radioService', () => ({
  resolvePlayableUrl: vi.fn(async () => 'https://ice.example/station-mp3'),
  registerRadioClick: vi.fn(),
}));

type Answer = 'abort' | 'refuse' | 'ok';

class FakeAudio extends EventTarget {
  static latest: FakeAudio | null = null;

  static plan: Answer[] = [];

  preload = '';

  src = '';

  paused = true;

  pause = vi.fn(() => { this.paused = true; });

  play = vi.fn(() => {
    const answer = FakeAudio.plan.shift() ?? 'ok';
    if (answer === 'abort') {
      const error = new Error('The operation was aborted.');
      error.name = 'AbortError';
      return Promise.reject(error);
    }
    if (answer === 'refuse') {
      const error = new Error('The element has no supported sources.');
      error.name = 'NotSupportedError';
      return Promise.reject(error);
    }
    this.paused = false;
    return Promise.resolve();
  });

  constructor() {
    super();
    FakeAudio.latest = this;
  }
}

const station = {
  id: 'somafm:groovesalad',
  name: 'SomaFM: Groove Salad',
  streamUrl: 'https://ice.example/station-mp3',
  genre: 'ambient',
  tags: ['ambient'],
  country: 'United States',
  countryCode: 'US',
  codec: 'mp3',
  bitrate: 256,
  source: 'somafm' as const,
};

describe('radio playback state', () => {
  beforeEach(() => {
    vi.resetModules();
    FakeAudio.latest = null;
    FakeAudio.plan = [];
    vi.stubGlobal('Audio', FakeAudio);
  });

  it('keeps a stream that aborts its first play loading, not refused', async () => {
    const { playRadioStation, subscribeRadio } = await import('../services/radioPlayback');
    const seen: Array<{ playing: boolean; loading: boolean; error: string }> = [];
    subscribeRadio((state) => seen.push({ playing: state.playing, loading: state.loading, error: state.error }));
    FakeAudio.plan = ['abort'];

    await playRadioStation(station);
    const player = FakeAudio.latest!;

    // Nothing was called a refusal, and the bar is not left spinning.
    expect(seen.some((state) => state.error !== '')).toBe(false);
    expect(seen[seen.length - 1].loading).toBe(false);
    expect(player.play).toHaveBeenCalledTimes(1);

    // The load is still in flight: it plays once more when the stream can.
    player.dispatchEvent(new Event('canplay'));
    expect(player.play).toHaveBeenCalledTimes(2);

    // The element's own event raises the state once the stream is on.
    player.dispatchEvent(new Event('playing'));
    expect(seen[seen.length - 1].playing).toBe(true);
  });

  it('still says so when the station really refuses', async () => {
    const { playRadioStation, subscribeRadio } = await import('../services/radioPlayback');
    const seen: Array<{ error: string }> = [];
    subscribeRadio((state) => seen.push({ error: state.error }));
    FakeAudio.plan = ['refuse'];

    await playRadioStation(station);

    expect(seen[seen.length - 1].error).toBe('Playback was refused. Tap play to try again.');
  });
});
