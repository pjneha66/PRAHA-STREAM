import { resolvePlayableUrl, registerRadioClick, type RadioStation } from './radioService';

/**
 * One live radio stream at a time, in its own audio element.
 *
 * The music player resolves every track through Octave and expects a duration,
 * a queue and lyrics — none of which a live station has. What radio shares with
 * it is the rule that only one thing plays at once: `RadioView` stops the music
 * player before tuning in, and `MusicPlayerProvider.playTrack` stops the radio.
 */

export interface RadioPlaybackState {
  station: RadioStation | null;
  playing: boolean;
  loading: boolean;
  error: string;
}

const idle: RadioPlaybackState = { station: null, playing: false, loading: false, error: '' };

let state: RadioPlaybackState = idle;
let audio: HTMLAudioElement | null = null;
let epoch = 0;
const listeners = new Set<(state: RadioPlaybackState) => void>();

function publish(next: Partial<RadioPlaybackState>): void {
  state = { ...state, ...next };
  listeners.forEach((listener) => listener(state));
}

function element(): HTMLAudioElement | null {
  if (audio) return audio;
  if (typeof Audio === 'undefined') return null;
  audio = new Audio();
  audio.preload = 'none';
  audio.addEventListener('playing', () => publish({ playing: true, loading: false }));
  audio.addEventListener('pause', () => publish({ playing: false }));
  audio.addEventListener('error', () => {
    if (state.station) publish({ playing: false, loading: false, error: 'This station did not answer.' });
  });
  return audio;
}

export const readRadioState = (): RadioPlaybackState => state;

export function subscribeRadio(listener: (state: RadioPlaybackState) => void): () => void {
  listeners.add(listener);
  listener(state);
  return () => listeners.delete(listener);
}

/**
 * Tunes a station. A playlist station (`.pls`/`.m3u`) is resolved first, and
 * the Radio Browser click that its vote count is made of is sent alongside.
 */
export async function playRadioStation(station: RadioStation): Promise<void> {
  const tag = ++epoch;
  publish({ station, playing: false, loading: true, error: '' });
  registerRadioClick(station);
  let url: string;
  try {
    url = await resolvePlayableUrl(station);
  } catch (error) {
    if (tag === epoch) publish({ loading: false, error: error instanceof Error ? error.message : 'Unable to tune this station.' });
    return;
  }
  // Another station was picked while this one resolved: it owns the element.
  if (tag !== epoch) return;
  const player = element();
  if (!player) {
    publish({ loading: false, error: 'Audio playback is unavailable here.' });
    return;
  }
  player.src = url;
  try {
    await player.play();
    publish({ loading: false, error: '' });
  } catch {
    if (tag === epoch) publish({ loading: false, playing: false, error: 'Playback was refused. Tap play to try again.' });
  }
}

export function toggleRadioPlay(): void {
  const player = audio;
  if (!player || !state.station) return;
  if (state.playing) {
    player.pause();
    publish({ playing: false });
    return;
  }
  void player.play()
    .then(() => publish({ error: '' }))
    .catch(() => publish({ error: 'Playback was refused. Tap play to try again.' }));
}

export function stopRadio(): void {
  epoch += 1;
  if (audio) {
    audio.pause();
    audio.removeAttribute('src');
    audio.load();
  }
  publish({ station: null, playing: false, loading: false, error: '' });
}

export function setRadioVolume(volume: number): void {
  if (!audio) return;
  audio.volume = Math.max(0, Math.min(1, volume));
}
