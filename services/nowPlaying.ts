import { Capacitor, registerPlugin, type PluginListenerHandle } from '@capacitor/core';

/**
 * Lock-screen / notification transport controls, engine-agnostic.
 *
 * The native service owns the MediaSession and a foreground notification; this
 * bridge only feeds it a title/artwork/snapshot and relays the OS button
 * presses back, so mpv and Media3 behave the same.
 */

export type NowPlayingAction = 'play' | 'pause' | 'seekTo' | 'seekBy';

export interface NowPlayingInfo {
  title: string;
  subtitle?: string;
  artworkUrl?: string;
  isPlaying: boolean;
  positionMs: number;
  durationMs: number;
}

interface PrahaNowPlayingPlugin {
  show(options: NowPlayingInfo): Promise<void>;
  update(options: NowPlayingInfo): Promise<void>;
  hide(): Promise<void>;
  addListener(
    eventName: 'control',
    listener: (event: { action: NowPlayingAction; value?: number }) => void,
  ): Promise<PluginListenerHandle>;
}

export const PrahaNowPlaying = registerPlugin<PrahaNowPlayingPlugin>('PrahaNowPlaying');

export function nowPlayingAvailable(): boolean {
  return Capacitor.isNativePlatform() && Capacitor.isPluginAvailable('PrahaNowPlaying');
}

export async function showNowPlaying(info: NowPlayingInfo): Promise<void> {
  if (!nowPlayingAvailable()) return;
  await PrahaNowPlaying.show(info).catch(() => undefined);
}

export async function updateNowPlaying(info: NowPlayingInfo): Promise<void> {
  if (!nowPlayingAvailable()) return;
  await PrahaNowPlaying.update(info).catch(() => undefined);
}

export async function hideNowPlaying(): Promise<void> {
  if (!nowPlayingAvailable()) return;
  await PrahaNowPlaying.hide().catch(() => undefined);
}

export async function onNowPlayingControl(
  listener: (action: NowPlayingAction, value?: number) => void,
): Promise<() => void> {
  if (!nowPlayingAvailable()) return () => undefined;
  const handle = await PrahaNowPlaying.addListener('control', (event) => listener(event.action, event.value));
  return () => { void handle.remove(); };
}
